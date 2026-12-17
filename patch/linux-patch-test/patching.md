# 各 VM に最新パッチを当てる手順

- 作成日: 2026-12-14
- Excel 版: [patching.xlsx](patching.xlsx)（この md と同じ内容。概要のシートと、サーバの種類ごとのシート。2 台あるものは VM ごとに行を分け、記入欄を付けた。`python3 scripts/gen-xlsx.py` で md から作り直せる）
- 前提: 設定は [yum-patch-settings.md](yum-patch-settings.md)、確認テストは [patch-settings-checks.md](patch-settings-checks.md)。接続は [connection.md](connection.md)（IAP 経由の SSH）
- 状態: 検証で実施済み（RESULTS.md の T5、T7、T8）
- Windows（WSUS）の手順は [../windows-patch-test](../windows-patch-test/) に移した

## 0. 順番

| 順 | VM | 内容 | 理由 |
|---|---|---|---|
| 1 | `ptc-yum` | RHUI から自分自身を更新する。続けて、クライアント用のパッケージを取得する | クライアントは Yum サーバにあるパッケージまでしか上がらない |
| 2 | `ptc-cli-rhel8`、`ptc-cli-rhel102` | ローカル repo から更新する | |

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
