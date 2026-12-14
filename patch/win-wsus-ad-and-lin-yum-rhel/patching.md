# 各 VM に最新パッチを当てる手順

- 作成日: 2026-12-14
- Excel 版: [patching.xlsx](patching.xlsx)（この md と同じ内容。概要のシートと、サーバの種類ごとのシート。2 台あるものは VM ごとに行を分け、記入欄を付けた。`python3 scripts/gen-xlsx.py` で md から作り直せる）
- 前提: 設定は [yum-patch-settings.md](yum-patch-settings.md)、確認テストは [patch-settings-checks.md](patch-settings-checks.md)。接続は [connection.md](connection.md)（IAP 経由の SSH／RDP）
- 状態: Linux の手順は検証で実施済み（RESULTS.md の T5、T7、T8）。Windows の手順は第 2 段階の計画で、構築時に確かめる

## 0. 順番

| 順 | VM | 内容 | 理由 |
|---|---|---|---|
| 1 | `ptc-yum` | RHUI から自分自身を更新する。続けて、クライアント用のパッケージを取得する | クライアントは Yum サーバにあるパッケージまでしか上がらない |
| 2 | `ptc-cli-rhel8`、`ptc-cli-rhel102` | ローカル repo から更新する | |
| 3 | `ptc-wsus` | 同期 → 承認 → ファイルの取得。WSUS 自身も更新する | Windows は WSUS で承認した KB までしか入らない |
| 4 | `ptc-win` | WSUS から更新する | 影響の小さいメンバーサーバから先に当てる |
| 5 | `ptc-ad` | WSUS から更新する（最後） | DC が 1 台だけなので、再起動中はドメインの認証と DNS が止まる |

各 VM で共通の流れ: **事前確認 → 更新 → 再起動（必要なら） → 事後確認**。事前確認には、確認テストの該当項目をそのまま使う。

> この手順は**パッチ本体をダウンロードする**。確認テスト（メタデータだけ）とは違い、ダウンロードした分だけ Cloud NAT のデータ処理料と下りの通信料がかかる。

## 1. Yum サーバ（ptc-yum、RHEL 8.10）

| No | 作業 | コマンド（root） | 確認／期待値 |
|---|---|---|---|
| 1-1 | 事前確認 | patch-settings-checks.md の YS01〜YS09 | すべて期待値どおり |
| 1-2 | ディスクの空き | `df -h /repo` | 使用率 80% 未満 |
| 1-3 | 有効な repo | `dnf repolist --enabled` | `google-compute-engine` と x86_64 の baseos・appstream の 3 つ |
| 1-4 | 更新の一覧 | `dnf check-update` | 終了コード 100（更新あり）または 0（更新なし） |
| 1-5 | 自分自身を更新 | `dnf -y update` | `Complete!` |
| 1-6 | 再起動の要否 | `dnf needs-restarting -r` | 終了コード 1 なら再起動が必要 |
| 1-7 | 再起動（必要なとき） | `systemctl reboot` | 起動後に `uname -r` が新しいカーネル |
| 1-8 | サービスの確認 | `systemctl is-active httpd squid` | active、active |
| 1-9 | repo 設定が戻っていない | `ls /etc/yum.repos.d/*.rpmsave /etc/yum.repos.d/*.rpmnew`、`dnf repolist --enabled` | なし、1-3 と同じ |
| 1-10 | クライアントの一覧を取る | 各クライアントで `rpm -qa --qf '%{NAME}.%{ARCH}\n' \| sort -u > /tmp/rhelN-client.list` を実行し、ローカル経由で Yum サーバの `/tmp/` に渡す | クライアントの台数分のファイル |
| 1-11 | RHEL 8 用の取得 | `bash /tmp/rhel8-download.sh /tmp/rhel8-client.list`（[scripts/rhel8-download.sh](scripts/rhel8-download.sh)） | 「[baseos] n 件を配置」「[appstream] n 件を配置」、modules.yaml の追加、振り分けできなかったファイルがない |
| 1-12 | RHEL 10.2 用の証明書 | RHEL 10.2 側の `/etc/pki/rhui/product/content.crt` と `key.pem` が、`/etc/pki/rhui-rhel10/` のコピーと同じか比べる（`sha256sum`） | 同じ。違えばコピーし直す（RHUI クライアントパッケージの更新で入れ替わる） |
| 1-13 | RHEL 10.2 用の取得 | `bash /tmp/rhel10-download.sh /tmp/rhel102-client.list`（[scripts/rhel10-download.sh](scripts/rhel10-download.sh)） | 1-11 と同じ（modules.yaml はない） |
| 1-14 | 事後確認 | YS07、YS09、SELinux（`find /repo ! -context '*:httpd_sys_content_t:*' \| wc -l`） | 4 つ、200×4、0 |

- 1-5 では RHUI と `google-compute-engine` の repo から更新する。Yum サーバ自身の `dnf update` は、検証では未実施（`check-update` で更新が出ることだけを確認した）。
- 1-11 と 1-13 は、各 repo の最新版を置く。古い版は消さないので、ディスクは少しずつ増える（[disk_size.md](disk_size.md)）。

## 2. Yum クライアント（ptc-cli-rhel8／ptc-cli-rhel102）

`N` は RHEL 8 なら `8`、RHEL 10.2 なら `10`。

| No | 作業 | コマンド（root） | 確認／期待値 |
|---|---|---|---|
| 2-1 | 事前確認 | patch-settings-checks.md の YC01〜YC05 | すべて期待値どおり |
| 2-2 | （RHEL 10.2 だけ）版の固定 | `cat /etc/dnf/vars/releasever` | `10.2` |
| 2-3 | 更新の一覧 | `dnf check-update` | 終了コード 100。1 で取得したパッケージが出る |
| 2-4 | 更新 | `dnf -y update`（`gpgcheck=1` で署名を検証する） | `Complete!` |
| 2-5 | 再起動の要否 | `dnf needs-restarting -r` | 終了コード 1 なら再起動が必要 |
| 2-6 | 再起動（必要なとき） | `systemctl reboot` | 起動後に `uname -r` が新しいカーネル |
| 2-7 | 事後確認（更新が残っていない） | `dnf check-update` | 終了コード 0 |
| 2-8 | 事後確認（repo 設定） | YC01〜YC03 | 標準の repo が無効のまま、`.rpmsave`／`.rpmnew` なし |
| 2-9 | 記録 | `rpm -qa --last \| head -30` | 今日の日付で更新されたパッケージ |

- 2-3 で更新が出ないときは、Yum サーバでの取得（1-11、1-13）が終わっているかを確かめる。
- RHEL 10.2 で `google-rhui-client-rhel10-eus` が更新されると、`rh-cloud.repo` が `enabled=1` に戻ることがある（RESULTS.md の T8）。2-8 で必ず確かめる。配らない場合は `/etc/dnf/dnf.conf` に `excludepkgs=google-rhui-client*` を書く。

## 3. WSUS サーバ（ptc-wsus、Windows Server 2022）

管理者の PowerShell で実行する。

| No | 作業 | コマンド（PowerShell） | 確認／期待値 |
|---|---|---|---|
| 3-1 | 事前確認 | patch-settings-checks.md の WS01〜WS04、WS08 | すべて期待値どおり |
| 3-2 | ディスクの空き | `Get-PSDrive C` | KB の取得に足りる空き（目安 20GB 以上） |
| 3-3 | 同期 | `$w = Get-WsusServer; $s = $w.GetSubscription(); $s.StartSynchronization()` | 開始する |
| 3-4 | 同期の終了を待つ | `$s.GetSynchronizationStatus()` が `NotProcessing` になったら `$s.GetLastSynchronizationInfo()` | `Result : Succeeded` |
| 3-5 | 必要な更新の一覧 | `Get-WsusUpdate -Classification All -Approval Unapproved -Status FailedOrNeeded \| Select -Expand Update \| Select Title,KnowledgebaseArticles` | クライアントが「必要」と報告した KB |
| 3-6 | 承認 | `Get-WsusUpdate -Classification All -Approval Unapproved -Status FailedOrNeeded \| Approve-WsusUpdate -Action Install -TargetGroupName "All Computers"` | 承認した件数分の更新が「承認済み」になる |
| 3-7 | ファイルの取得を待つ | `$w.GetContentDownloadProgress()` | `DownloadedBytes` が `TotalBytesToDownload` と同じになる |
| 3-8 | 自分自身を更新 | §4 の 4-3〜4-6 を WSUS サーバ上で実行する（GPO で自分を WSUS に向けておく） | 承認した KB が入る |
| 3-9 | 再起動の後の確認 | WS08、WS09 | `Started`、200 |

- 承認すると、WSUS はその KB のファイルだけを Squid 経由で取りに行く。確認テストの WS07（ファイル 0 件）は、この手順の後は成り立たない。
- 不要になった更新や古い版は、定期的に「サーバー クリーンアップ ウィザード」（`Invoke-WsusServerCleanup -CleanupObsoleteUpdates -CleanupUnneededContentFiles`）で消す。
- Squid の access.log に `TCP_DENIED` が出たら、ファイルの取得先（`*.download.windowsupdate.com`、`*.delivery.mp.microsoft.com` など）を ACL に追加する。

## 4. Windows クライアント（ptc-win → ptc-ad の順）

管理者の PowerShell で実行する。閉域なので PSWindowsUpdate などのモジュールは使わず、Windows 標準の COM（Windows Update Agent API）を使う。

| No | 作業 | コマンド（PowerShell） | 確認／期待値 |
|---|---|---|---|
| 4-1 | 事前確認 | patch-settings-checks.md の WC02〜WC05 | すべて期待値どおり |
| 4-2 | （ptc-ad だけ）DC の状態 | `dcdiag /q`、`repadmin /replsummary` | エラーなし |
| 4-3 | 検索 | `$ss = New-Object -ComObject Microsoft.Update.Session; $r = $ss.CreateUpdateSearcher().Search("IsInstalled=0 and Type='Software'"); $r.Updates \| % { $_.Title }` | 3-6 で承認した KB が出る |
| 4-4 | ダウンロード（WSUS から） | `$c = New-Object -ComObject Microsoft.Update.UpdateColl; $r.Updates \| % { $_.AcceptEula(); [void]$c.Add($_) }; $d = $ss.CreateUpdateDownloader(); $d.Updates = $c; $d.Download().ResultCode` | 2（成功） |
| 4-5 | インストール | `$i = $ss.CreateUpdateInstaller(); $i.Updates = $c; $res = $i.Install(); $res.ResultCode; $res.RebootRequired` | 2（成功）。再起動が必要なら `True` |
| 4-6 | 再起動（必要なとき） | `Restart-Computer` | 起動して RDP で入れる |
| 4-7 | 事後確認（更新が残っていない） | 4-3 の検索をもう一度 | 0 件 |
| 4-8 | 事後確認（入った KB） | `Get-HotFix \| Sort InstalledOn -Desc \| Select -First 10` | 今日の日付の KB |
| 4-9 | 事後確認（WSUS への報告） | WSUS で `Get-WsusComputer -NameIncludes ptc-` | 最終報告の時刻が新しくなり、「必要」な更新が 0 |
| 4-10 | （ptc-ad だけ）DC の状態 | 4-2 をもう一度、`Get-Service NTDS,DNS,Netlogon` | エラーなし、すべて Running |

- `AUOptions=2`（通知のみ）にしてあるので、自動ではインストールされない。この手順で手動で入れる。
- 画面から行う場合は「設定 → Windows Update → 更新プログラムのチェック」でもよい（向き先は WSUS）。
- ptc-ad を再起動している間は、ドメインの認証と DNS が止まる。ほかの VM の作業が終わってから行う。
