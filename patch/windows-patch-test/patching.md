# 各 VM に最新パッチを当てる手順（WSUS 経由）

- 作成日: 2026-12-15（`../linux-patch-test` の 2026-12-14 版の §3・§4 を、この環境に合わせて書き直した）
- 前提: 確認テストは [patch-settings-checks.md](patch-settings-checks.md)。接続は IAP 経由の SSH／RDP（README §4）
- 状態: 計画。構築後に README の T6（**要承認**）として確かめる
- `<s>` は拠点（`h` = 本番、`d` = 災対）。本番と災対は WSUS が独立しているので、**承認は WSUS ごとに行う**

## 0. 順番

| 順 | VM | 内容 | 理由 |
|---|---|---|---|
| 1 | `wsp-h-wsus`、`wsp-d-wsus` | 同期 → 承認 → ファイルの取得 | Windows は WSUS で承認した KB までしか入らない |
| 2 | `wsp-h-cli`、`wsp-d-cli` | WSUS から更新する | 影響の小さいメンバーサーバから先に当てる |
| 3 | `wsp-d-dc` → `wsp-h-dc` | WSUS から更新する（1 台ずつ） | DC は 2 台あるので、1 台ずつ再起動すれば認証と DNS は止まらない。DC は OU=Prod／DR の外なので、当てる場合は GPO のリンクを別に決める |
| 4 | `wsp-h-wsus`、`wsp-d-wsus` 自身 | 承認した KB を当てる | WSUS 自身は GPO の対象外。自分自身を向き先にするか、Microsoft Update から直接取るかを決める |

各 VM で共通の流れ: **事前確認 → 更新 → 再起動（必要なら） → 事後確認**。事前確認には、確認テストの該当項目をそのまま使う。

> この手順は**パッチ本体をダウンロードする**。確認テスト（メタデータだけ）とは違い、ダウンロードした分だけ Cloud NAT のデータ処理料がかかる（WSUS 2 台分）。

## 1. WSUS サーバ（wsp-h-wsus／wsp-d-wsus）

管理者の PowerShell で実行する。

| No | 作業 | コマンド（PowerShell） | 確認／期待値 |
|---|---|---|---|
| 1-1 | 事前確認 | patch-settings-checks.md の WS01、WS04、WS07 | すべて期待値どおり |
| 1-2 | ディスクの空き | `Get-PSDrive W` | KB の取得に足りる空き（目安 20GB 以上） |
| 1-3 | 同期 | `$w = Get-WsusServer; $s = $w.GetSubscription(); $s.StartSynchronization()` | 開始する |
| 1-4 | 同期の終了を待つ | `$s.GetSynchronizationStatus()` が `NotProcessing` になったら `$s.GetLastSynchronizationInfo()` | `Result : Succeeded` |
| 1-5 | 必要な更新の一覧 | `Get-WsusUpdate -Classification All -Approval Unapproved -Status FailedOrNeeded \| Select -Expand Update \| Select Title,KnowledgebaseArticles` | クライアントが「必要」と報告した KB |
| 1-6 | 承認 | `Get-WsusUpdate -Classification All -Approval Unapproved -Status FailedOrNeeded \| Approve-WsusUpdate -Action Install -TargetGroupName "All Computers"` | 承認した件数分の更新が「承認済み」になる |
| 1-7 | ファイルの取得を待つ | `$w.GetContentDownloadProgress()` | `DownloadedBytes` が `TotalBytesToDownload` と同じになる |

- 承認すると、WSUS はその KB のファイルだけを Microsoft Update から取りに行く。確認テストの WS06（ファイル 0 件）は、この手順の後は成り立たない。
- 本番と災対で承認がずれないよう、同じ KB を承認したことを両方の `Get-WsusUpdate -Approval Approved` で確かめる。
- 不要になった更新や古い版は、定期的に `Invoke-WsusServerCleanup -CleanupObsoleteUpdates -CleanupUnneededContentFiles` で消す。

## 2. Windows クライアント（wsp-h-cli／wsp-d-cli）、DC

管理者の PowerShell で実行する。閉域なので PSWindowsUpdate などのモジュールは使わず、Windows 標準の COM（Windows Update Agent API）を使う。

| No | 作業 | コマンド（PowerShell） | 確認／期待値 |
|---|---|---|---|
| 2-1 | 事前確認 | patch-settings-checks.md の WC02〜WC05 | すべて期待値どおり |
| 2-2 | （DC だけ）DC の状態 | `dcdiag /q`、`repadmin /replsummary` | エラーなし |
| 2-3 | 検索 | `$ss = New-Object -ComObject Microsoft.Update.Session; $r = $ss.CreateUpdateSearcher().Search("IsInstalled=0 and Type='Software'"); $r.Updates \| % { $_.Title }` | 1-6 で承認した KB が出る |
| 2-4 | ダウンロード（WSUS から） | `$c = New-Object -ComObject Microsoft.Update.UpdateColl; $r.Updates \| % { $_.AcceptEula(); [void]$c.Add($_) }; $d = $ss.CreateUpdateDownloader(); $d.Updates = $c; $d.Download().ResultCode` | 2（成功） |
| 2-5 | インストール | `$i = $ss.CreateUpdateInstaller(); $i.Updates = $c; $res = $i.Install(); $res.ResultCode; $res.RebootRequired` | 2（成功）。再起動が必要なら `True` |
| 2-6 | 再起動（必要なとき） | `Restart-Computer` | 起動して SSH／RDP で入れる |
| 2-7 | 事後確認（更新が残っていない） | 2-3 の検索をもう一度 | 0 件 |
| 2-8 | 事後確認（入った KB） | `Get-HotFix \| Sort InstalledOn -Desc \| Select -First 10` | 今日の日付の KB |
| 2-9 | 事後確認（WSUS への報告） | 自拠点の WSUS で `Get-WsusComputer -NameIncludes wsp-` | 最終報告の時刻が新しくなり、「必要」な更新が 0 |
| 2-10 | （DC だけ）DC の状態 | 2-2 をもう一度、`Get-Service NTDS,DNS,Netlogon` | エラーなし、すべて Running |

- `AUOptions=2`（ダウンロード前に通知）にしてあるので、自動ではインストールされない。この手順で手動で入れる。
- 2-4〜2-5 は SSH のセッションから COM で実行すると、ダウンロードやインストールが拒否されることがある（リモートのセッションの制限）。その場合は RDP で同じコマンドを実行するか、「設定 → Windows Update → 更新プログラムのチェック」を使う（向き先は WSUS）。構築時に確かめる。
- DC は 1 台ずつ当てる。もう一方の DC が動いていれば、ドメインの認証と DNS は止まらない。
