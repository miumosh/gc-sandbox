# パッチ配信：設定の確認テスト（WSUS／Windows クライアント）

- 作成日: 2026-12-15（`../linux-patch-test` の 2026-12-14 版の §3・§4 を、この環境に合わせて書き直した）
- 方針: **疎通とメタデータの取得までで確かめる**。KB の本体はダウンロードしない
- 状態: 2026-12-15 に構築し、`setup.sh clients`／`status` の範囲で確認（[RESULTS.md](RESULTS.md)）
- `<s>` は拠点（`h` = 本番・東京、`d` = 災対・大阪）。本番と災対の両方で行い、**それぞれが自拠点の WSUS を使っていること**を確かめる

| サーバ | VM | IP | 向き先 |
|---|---|---|---|
| WSUS サーバ | `wsp-h-wsus`／`wsp-d-wsus` | 10.50.0.10／10.50.10.10 | Microsoft Update（Cloud NAT） |
| DC | `wsp-h-dc`／`wsp-d-dc` | 10.50.1.10／10.50.11.10 | — |
| Windows クライアント | `wsp-h-cli`／`wsp-d-cli` | 10.50.1.20／10.50.11.20 | GPO `WSUS-Prod` → wsp-h-wsus／`WSUS-DR` → wsp-d-wsus |

## 1. WSUS サーバ（wsp-h-wsus／wsp-d-wsus）

管理者の PowerShell で実行する。`$w = Get-WsusServer`、`$s = $w.GetSubscription()` を先に実行しておく。まとめて見るときは `scripts/setup.sh status`。

| ID | 確認すること | 確認方法（PowerShell） | 期待値 |
|---|---|---|---|
| WS01 | Microsoft Update に届く（NAT） | `Test-NetConnection sws.update.microsoft.com -Port 443` | `True` |
| WS02 | 上流の設定 | `$w.GetConfiguration() \| Select SyncFromMicrosoftUpdate,UseProxy` | `True`、`False` |
| WS03 | 製品と分類 | `$s.GetUpdateCategories() \| Select Title`、`$s.GetUpdateClassifications() \| Select Title` | `Microsoft Server Operating System-24H2`、4 つの分類 |
| WS04 | 同期の結果 | `$s.GetLastSynchronizationInfo()` | `Result : Succeeded` |
| WS05 | メタデータが入った | `(Get-WsusUpdate -Approval AnyExceptDeclined -Status Any).Count` | 1 以上 |
| WS06 | ファイルは取っていない | `(Get-ChildItem W:\WSUS\WsusContent -Recurse -File).Count` | 0（承認していないため） |
| WS07 | IIS で公開している | `Get-WebAppPoolState WsusPool`、`Test-NetConnection localhost -Port 8530` | `Started`、`True` |
| WS08 | クライアント向けの URL | `Invoke-WebRequest http://localhost:8530/ClientWebService/client.asmx -UseBasicParsing`、同 `/SimpleAuthWebService/SimpleAuth.asmx` | 200（`/selfupdate/wuident.cab` は Windows Server 2025 の WSUS では 404 になる。仮想ディレクトリがない） |
| WS09 | Windows ファイアウォール | `Get-NetFirewallRule -Name WSUS-HTTP-8530 \| Select Enabled,Profile` | `True`、`Any` |
| WS10 | 自拠点のクライアントだけが登録された（§3 の後） | `Get-WsusComputer -All` | wsp-h-wsus には `wsp-h-cli` だけ、wsp-d-wsus には `wsp-d-cli` だけ。最終報告の時刻が入っている |

- 同期そのもの（`$s.StartSynchronization()`）は `setup.sh wsus` で行う。このテストでは結果だけを確かめる（WS04）。

## 2. DC（wsp-h-dc／wsp-d-dc）

| ID | 確認すること | 確認方法（PowerShell） | 期待値 |
|---|---|---|---|
| AD01 | DC の状態 | `dcdiag /q` | エラーなし |
| AD02 | 複製 | `repadmin /replsummary` | 失敗 0 |
| AD03 | サイト | `Get-ADDomainController -Filter * \| Select Name,Site,IPv4Address` | wsp-h-dc が Tokyo、wsp-d-dc が Osaka |
| AD04 | OU とクライアント | `Get-ADComputer -Filter * -SearchBase "OU=PatchTargets,DC=corp,DC=wsp,DC=test" \| Select Name,DistinguishedName` | wsp-h-cli が OU=Prod、wsp-d-cli が OU=DR |
| AD05 | GPO のリンク | `Get-GPInheritance "OU=Prod,OU=PatchTargets,DC=corp,DC=wsp,DC=test"`（DR も） | Prod に `WSUS-Prod`、DR に `WSUS-DR` |
| AD06 | GPO の値 | `Get-GPRegistryValue -Name WSUS-Prod -Key HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate`（DR も） | `WUServer` が各拠点の WSUS |
| AD07 | 閉域 | `Test-NetConnection fe2.update.microsoft.com -Port 443` | `False` |

## 3. Windows クライアント（wsp-h-cli／wsp-d-cli）

管理者の PowerShell で実行する。**`gpupdate /force` は実行しない**。ポリシーはドメイン参加後の起動時と、その後の自動更新（既定で約 90 分ごと）で反映されるので、その結果だけを確かめる。まとめて見るときは `scripts/setup.sh clients`（`ps/win-wu-check.ps1`）。

| ID | 確認すること | 確認方法（PowerShell） | 期待値 |
|---|---|---|---|
| WC01 | ポリシーが適用された | `gpresult /r /scope computer` | 「適用された GPO」に、h は `WSUS-Prod`、d は `WSUS-DR` が出る（もう一方は出ない） |
| WC02 | レジストリの値 | `Get-ItemProperty HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate`、同 `\AU` | `WUServer`＝`WUStatusServer`＝`http://wsp-<s>-wsus.corp.wsp.test:8530`、`UseWUServer=1`、`AUOptions=2`、`DoNotConnectToWindowsUpdateInternetLocations=1` |
| WC03 | WSUS に届く | `Test-NetConnection wsp-<s>-wsus.corp.wsp.test -Port 8530` | `True` |
| WC04 | WSUS の Web サービスに届く | `Invoke-WebRequest http://wsp-<s>-wsus.corp.wsp.test:8530/ClientWebService/client.asmx -UseBasicParsing` | 200 |
| WC05 | Windows Update の向き先 | `(New-Object -ComObject Microsoft.Update.ServiceManager).Services \| Select Name,IsDefaultAUService` | `Windows Server Update Service` が既定（`True`） |
| WC06 | KB の一覧 | `$r = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().Search("IsInstalled=0")` → `$r.ResultCode`、`$r.Updates \| % { $_.KBArticleIDs[0] + " " + $_.Title }` | `ResultCode`＝2（成功）。承認した更新だけが出る（未承認なら 0 件でも正常） |
| WC07 | WSUS 側に報告された | 自拠点の WSUS で `Get-WsusComputer -All`、`Get-WsusUpdate -Classification All -Status Needed` | クライアントが登録され、「必要」な更新が数えられている（WS10） |
| WC08 | 閉域 | `Test-NetConnection fe2.update.microsoft.com -Port 443` | `False` |
| WC09 | ライセンス認証（KMS） | `cscript //nologo C:\Windows\System32\slmgr.vbs /dli` | `License Status: Licensed` |

- WC01 で GPO が出ないとき（参加直後など）は、次の自動更新を待つ。すぐに確かめたい場合に `gpupdate /force` を使うかどうかは、別に判断する。
- WC06 の検索はメタデータだけを取る（ダウンロードやインストールはしない）。WSUS に名前が出る（WC07）まで、数分〜数十分かかることがある。
