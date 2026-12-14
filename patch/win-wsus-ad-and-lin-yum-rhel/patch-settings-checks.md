# パッチ配信：設定の確認テスト（Yum／WSUS）

- 作成日: 2026-12-14
- 出典: [patch-verification-summary.html](patch-verification-summary.html) の各タブの「確認すること」から抜き出して、テスト項目として整理した
- Excel 版: [patch-settings-checks.xlsx](patch-settings-checks.xlsx)（この md と同じ内容。サーバの種類ごとに 1 シートで、計 4 シート。2 台あるものは VM ごとに行を分け、記入欄を付けた。`python3 scripts/gen-xlsx.py` で md から作り直せる）
- 方針: **疎通とメタデータの取得までで確かめる**。パッケージや KB の本体はダウンロードしない
- 状態: Yum サーバと Yum クライアントは第 1 段階で確認済み（[yum-patch-settings-check.md](yum-patch-settings-check.md)）。WSUS と Windows クライアントは第 2 段階で行う（IP アドレスは予定）

| サーバ | VM | IP | 状態 |
|---|---|---|---|
| Yum サーバ | `ptc-yum`（RHEL 8.10） | 10.30.0.10 | 確認済み |
| Yum クライアント | `ptc-cli-rhel8`（RHEL 8.10）、`ptc-cli-rhel102`（RHEL 10.2 EUS） | 10.30.1.2、10.30.1.3 | 確認済み |
| WSUS サーバ | `ptc-wsus`（Windows Server 2022） | 10.30.1.10（予定） | これから |
| Windows クライアント | `ptc-ad`（DC）、`ptc-win`（WS2022） | 10.30.1.20、10.30.1.30（予定） | これから |

## 1. Yum サーバ（ptc-yum）

root で実行する。RHUI の証明書は相対パスではなく、**`sudo` と絶対パス**で指定する。秘密鍵 `key.pem` は root しか読めない。また、curl は相対パスのファイルをカレントディレクトリで探す。ホームディレクトリで `--cert content.crt` と書くと `fopen: No such file or directory` になる（2026-12-14 に発生）。

```bash
R=https://rhui.googlecloud.com/pulp/content/content
P8=/etc/pki/rhui;  P10=/etc/pki/rhui-rhel10
```

| ID | 確認すること | 確認方法 | 期待値 |
|---|---|---|---|
| YS01 | RHUI に出られる（NAT） | `getent ahostsv4 rhui.googlecloud.com` | IP が返る（35.190.247.88） |
| YS02 | RHUI に出られる（証明書なしでは拒否される） | `curl -sS -o /dev/null -w '%{http_code}\n' $R/dist/rhel8/rhui/8/x86_64/baseos/os/repodata/repomd.xml` | 403 |
| YS03 | 証明書でメタデータを取れる（RHEL 8 baseos） | `sudo curl -sS -o /dev/null -w '%{http_code}\n' --cacert $P8/ca.crt --cert $P8/product/content.crt --key $P8/key.pem $R/dist/rhel8/rhui/8/x86_64/baseos/os/repodata/repomd.xml` | 200 |
| YS04 | 証明書でメタデータを取れる（RHEL 8 appstream） | YS03 の `baseos` を `appstream` にする | 200 |
| YS05 | 証明書でメタデータを取れる（RHEL 10.2 baseos） | `sudo curl -sS -o /dev/null -w '%{http_code}\n' --cacert $P10/ca.crt --cert $P10/content.crt --key $P10/key.pem $R/eus/rhel10/rhui/10.2/x86_64/baseos/os/repodata/repomd.xml` | 200 |
| YS06 | 証明書でメタデータを取れる（RHEL 10.2 appstream） | YS05 の `baseos` を `appstream` にする | 200 |
| YS07 | repodata がある | `ls /repo/RHEL{8,10}/{baseos,appstream}/repodata/repomd.xml` | 4 つ |
| YS08 | httpd で配れる（サービス） | `systemctl is-active httpd`、`ss -ltn 'sport = :80'` | active、80 番で待ち受け |
| YS09 | httpd で配れる（HTTP） | `for p in RHEL8/baseos RHEL8/appstream RHEL10/baseos RHEL10/appstream; do curl -s -o /dev/null -w "$p %{http_code}\n" http://10.30.0.10/$p/repodata/repomd.xml; done` | 4 つとも 200 |

- RHEL 10.2 のメタデータは、RHEL 10.2 から**コピーした**証明書（`/etc/pki/rhui-rhel10/`）で取る。RHEL 8 の証明書では 403 になる（RESULTS.md の T3）。
- YS09 が 403 のときは SELinux のラベルを確かめる（`find /repo ! -context '*:httpd_sys_content_t:*' | wc -l` が 0）。

## 2. Yum クライアント（ptc-cli-rhel8／ptc-cli-rhel102）

root で実行する。`N` は RHEL 8 なら `8`、RHEL 10.2 なら `10`。

| ID | 確認すること | 確認方法 | 期待値 |
|---|---|---|---|
| YC01 | 標準の repo が無効 | `grep -c '^enabled *= *1' /etc/yum.repos.d/rh-cloud.repo /etc/yum.repos.d/google-cloud.repo` | どちらも 0 |
| YC02 | 標準の repo ファイルが更新で置き換わっていない | `ls /etc/yum.repos.d/*.rpmsave /etc/yum.repos.d/*.rpmnew` | なし |
| YC03 | 有効な repo | `dnf repolist --enabled` | `local-rhelN-baseos`、`local-rhelN-appstream` だけ |
| YC04 | Yum サーバに届く | `curl -s -o /dev/null -w '%{http_code}\n' http://10.30.0.10/RHELN/baseos/repodata/repomd.xml`（appstream も） | 200 |
| YC05 | メタデータの取得 | `dnf clean all && dnf makecache; echo $?` | 0 |
| YC06 | 更新の確認 | `dnf check-update; echo $?` | 0（更新なし）か 100（更新あり） |
| YC07 | 閉域（RHUI） | `curl -m 8 -sS https://rhui.googlecloud.com/; echo $?` | タイムアウト（28） |
| YC08 | 閉域（Google のパッケージサーバ） | `curl -m 8 -sS https://packages.cloud.google.com/; echo $?` | タイムアウト（28） |

- 自動化したもの: [scripts/check-client.sh](scripts/check-client.sh)。YC01〜YC08 は、それぞれ C02・C03、C04、C05、C07、C11、C12、C09、C10 に当たる。

## 3. WSUS サーバ（ptc-wsus）

管理者の PowerShell で実行する。`$w = Get-WsusServer`、`$s = $w.GetSubscription()` を先に実行しておく。

| ID | 確認すること | 確認方法（PowerShell） | 期待値 |
|---|---|---|---|
| WS01 | Microsoft Update に届く（Squid まで） | `Test-NetConnection 10.30.0.10 -Port 3128` | `TcpTestSucceeded : True` |
| WS02 | Microsoft Update に届く（Squid 経由） | `Invoke-WebRequest https://sws.update.microsoft.com/ServerSyncWebService/ServerSyncWebService.asmx -Proxy http://10.30.0.10:3128 -UseBasicParsing` | HTTP の応答が返る（プロキシの 403 ではない） |
| WS03 | Microsoft Update に届く（Squid の記録） | Yum サーバで `sudo tail /var/log/squid/access.log` | `TCP_TUNNEL/200 CONNECT sws.update.microsoft.com:443`。`TCP_DENIED/403` があれば ACL に追加する |
| WS04 | インターネットには直接出られない | `Test-NetConnection sws.update.microsoft.com -Port 443` | `False` |
| WS06 | メタデータが入った | `(Get-WsusUpdate -Approval AnyExceptDeclined -Status Any).Count` | 1 以上 |
| WS07 | ファイルは取っていない | `(Get-ChildItem C:\WSUS\WsusContent -Recurse -File).Count` | 0（承認していないため） |
| WS08 | IIS で公開している | `Get-WebAppPoolState WsusPool`、`Test-NetConnection localhost -Port 8530` | `Started`、`True` |
| WS09 | クライアント向けの URL | `Invoke-WebRequest http://localhost:8530/selfupdate/wuident.cab -UseBasicParsing`、同 `/ClientWebService/client.asmx` | 200 |
| WS10 | Windows ファイアウォール | `Get-NetFirewallRule -DisplayName "*Update Services*" \| Select DisplayName,Enabled` | 8530 番の受信が許可されている（ない場合は追加する） |
| WS11 | クライアントが登録された（Windows クライアントの確認の後） | `Get-WsusComputer -All` | `ptc-ad`、`ptc-win` が出て、最終報告の時刻が入っている |

<!--
| WS05 | 同期の成功（メタデータ） | `$s.StartSynchronization()` → 終わったら `$s.GetLastSynchronizationInfo()` | `Result : Succeeded` |
  ★メモ: 同期そのものは今回のテストでは実施しない。同期は手順書（patching.md）の作業として行い、このテストでは結果だけを確かめる（WS06）。
-->

- WS05（同期）は、表の下にコメントアウトして残した（表示されない。表の中にコメントを書くと、表がそこで切れるため）。Excel では「実施しない（メモ）」として灰色で残した。
- Squid の今の ACL には `windowsupdate.microsoft.com` がない。WS03 で `TCP_DENIED` が出たら、ログに出たドメインを追加する。親子関係のドメインを両方並べると、squid 4 は起動しない。

## 4. Windows クライアント（ptc-ad／ptc-win）

管理者の PowerShell で実行する。**`gpupdate /force` は実行しない**。ポリシーは自動で反映される（既定で約 90 分ごと）ので、その結果だけを確かめる。

| ID | 確認すること | 確認方法（PowerShell） | 期待値 |
|---|---|---|---|
| WC01 | ポリシーが適用された（確認のみ） | `gpresult /r /scope computer` | WSUS 用の GPO が「適用された GPO」に出る |
| WC02 | レジストリの値 | `Get-ItemProperty HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate`、同 `\AU` | `WUServer`＝`WUStatusServer`＝`http://10.30.1.10:8530`、`UseWUServer=1`、`AUOptions=2`、`DoNotConnectToWindowsUpdateInternetLocations=1` |
| WC03 | WSUS に届く | `Test-NetConnection 10.30.1.10 -Port 8530` | `True` |
| WC04 | WSUS からファイルを取れる | `Invoke-WebRequest http://10.30.1.10:8530/selfupdate/wuident.cab -UseBasicParsing` | 200 |
| WC05 | Windows Update の向き先 | `(New-Object -ComObject Microsoft.Update.ServiceManager).Services \| Select Name,IsDefaultAUService` | `Windows Server Update Service` が既定（`True`） |
| WC06 | KB の一覧 | `$r = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().Search("IsInstalled=0")` → `$r.ResultCode`、`$r.Updates \| % { $_.KBArticleIDs[0] + " " + $_.Title }` | `ResultCode`＝2（成功）。承認した更新だけが出る（未承認なら 0 件でも正常） |
| WC07 | WSUS 側に報告された | WSUS で `Get-WsusComputer -All`、`Get-WsusUpdate -Classification All -Status Needed` | クライアントが登録され、「必要」な更新が数えられている |
| WC08 | 閉域 | `Test-NetConnection fe2.update.microsoft.com -Port 443` | `False` |

- WC01 で GPO が出ないとき（作ったばかりなど）は、次の自動更新を待つ。すぐに確かめたい場合に `gpupdate /force` を使うかどうかは、別に判断する。
- ドメインに参加しないサーバは、GPO ではなくレジストリに直接書く。そのため WC01 は対象外で、WC02 から確かめる。
- WC06 の検索はメタデータだけを取る（ダウンロードやインストールはしない）。WSUS に名前が出る（WC07）まで、数分〜数十分かかることがある。
