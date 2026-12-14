# Yum パッチ配信：動作確認テスト

- 実施日: 2026-12-13
- 方針: **パッケージのダウンロードはしない**。使うのはメタデータの `repomd.xml`（数 KB）と、テスト用ファイル（`/repo/test/hello.txt`、試験後に削除）だけ
- スクリプト: [scripts/check-yum.sh](scripts/check-yum.sh)（Yum サーバ）、[scripts/check-client.sh](scripts/check-client.sh)（クライアント。RHEL 8／10 共通）
- 実行方法（root で実行。出力は `ID|PASS/FAIL|詳細`）:

```bash
cd scripts
./ssh.sh ptc-yum 'cat > /tmp/check-yum.sh' < check-yum.sh
./ssh.sh ptc-yum 'sudo bash /tmp/check-yum.sh </dev/null'          # 先に実行（テスト用ファイルを作る）
./ssh.sh ptc-cli-rhel8 'cat > /tmp/check-client.sh' < check-client.sh
./ssh.sh ptc-cli-rhel8 'sudo bash /tmp/check-client.sh </dev/null'
./ssh.sh ptc-yum 'sudo rm -rf /repo/test'                           # 最後にテスト用ファイルを消す
```

## 結果のまとめ

| サーバ | テスト数 | PASS | FAIL |
|---|---|---|---|
| Yum サーバ（RHEL 8.10） | 29 | **29** | 0 |
| クライアント RHEL 8.10 | 18（＋情報 1） | **18** | 0 |
| クライアント RHEL 10.2 | 18（＋情報 1） | **18** | 0 |

初回は RHEL 10.2 の C16 が FAIL になった。原因はテストの書き方だった：RHEL 10 の rpm 4.19 は、同じ署名を `rpm -qi` の Signature 欄に 2 行表示する。重複を除くように直して再実行し、PASS になった。

## 1. Yum サーバ

| ID | 分類 | 確認すること | 確認方法（要点） | 期待値 | 結果 |
|---|---|---|---|---|---|
| Y01 | OS | OS のバージョン | `/etc/os-release` | 8.10 | PASS |
| Y02 | SELinux | SELinux の状態 | `getenforce` | Enforcing | PASS |
| Y03 | httpd | 起動していて、自動起動が有効 | `systemctl is-active/is-enabled httpd` | active/enabled | PASS |
| Y04 | httpd | 設定の構文 | `httpd -t` | Syntax OK | PASS |
| Y05 | httpd | 実際の DocumentRoot | `httpd -S` の `Main DocumentRoot` | `/repo` | PASS |
| Y06 | httpd | 80 番で待ち受けている | `ss -ltn 'sport = :80'` | 待ち受けあり | PASS（`*:80`） |
| Y07 | リポジトリ | 各 repo に `repodata/repomd.xml` がある | `/repo/RHEL{8,10}/{baseos,appstream}/repodata/repomd.xml` | 4/4 | PASS |
| Y08 | SELinux | `/repo` のラベルの規則が登録されている | `semanage fcontext -l` | `/repo(/.*)?` → `httpd_sys_content_t` | PASS |
| Y09 | SELinux | `/repo` 以下に違うラベルのファイルがない | `find /repo ! -context '*:httpd_sys_content_t:*'` | 0 件 | PASS |
| Y10 | 公開 | httpd で各 repo の `repomd.xml` を取れる | `curl http://10.30.0.10/<repo>/repodata/repomd.xml` | 200×4 | PASS |
| Y11 | 公開 | 新しく置いたファイルを httpd で取れる | `/repo/test/hello.txt` を作って `curl` | 中身が取れる | PASS |
| Y12 | モジュール | RHEL 8 の appstream に modules がある | `repomd.xml` に `<data type="modules">` | 1 | PASS |
| Y13 | RHUI | RHUI のホスト名を引ける | `getent ahostsv4 rhui.googlecloud.com` | IP が返る | PASS（35.190.247.88） |
| Y14 | RHUI | 証明書なしでは拒否される（アクセス制御が効いている） | `curl`（証明書なし）で RHEL 8 baseos の `repomd.xml` | 403 | PASS |
| Y15 | RHUI | RHEL 8 の証明書で baseos を取れる（NAT 経由の疎通を含む） | `curl --cert /etc/pki/rhui/product/content.crt --key ...` | 200 | PASS |
| Y16 | RHUI | 同上、appstream | 同上 | 200 | PASS |
| Y17-baseos | RHUI | コピーした RHEL 10 の証明書で、RHEL 10.2 EUS の baseos を取れる | `curl --cert /etc/pki/rhui-rhel10/content.crt ...` | 200 | PASS |
| Y17-appstream | RHUI | 同上、appstream | 同上 | 200 | PASS |
| Y18-product | 証明書 | RHEL 8 の証明書が秘密鍵と一致し、1 年以上有効 | 公開鍵の比較、`openssl x509 -checkend` | 一致・有効 | PASS（期限 2052-04-07） |
| Y18-rhui-rhel10 | 証明書 | RHEL 10 の証明書（コピー）が秘密鍵と一致し、1 年以上有効 | 同上 | 一致・有効 | PASS（期限 2053-03-21） |
| Y19 | repo 設定 | 有効な repo が推奨どおり | `dnf repolist --enabled`（キャッシュの範囲。メタデータの取得はしない） | `google-compute-engine`、x86_64 の baseos・appstream の 3 つ | PASS |
| Y20 | repo 設定 | RHEL 10 の repo が無効 | `rh10-rh-cloud.repo` の `enabled=1` の数 | 0 | PASS |
| Y21 | repo 設定 | 標準の repo ファイルが更新で置き換わっていない | `/etc/yum.repos.d/*.rpmsave`、`*.rpmnew` | なし | PASS |
| Y22 | GPG | rpmdb に Red Hat の release key 2 がある | `rpm -q gpg-pubkey-fd431d51` | あり | PASS |
| Y23 | GPG | 置いてある RHEL 10 のパッケージの署名を RHEL 8 の rpm で検証できる | `rpm -K /repo/RHEL10/baseos/Packages/bash-*.rpm` | signatures OK | PASS |
| Y24 | GPG | 置いてある RHEL 8 のパッケージの署名を検証できる | `rpm -K /repo/RHEL8/baseos/Packages/bash-*.rpm` | signatures OK | PASS |
| Y25 | ツール | 必要なコマンドがある | `createrepo_c`、`modifyrepo_c`、`dnf download`、`semanage`、`restorecon` | すべてある | PASS |
| Y26 | Squid | 起動していて、設定に誤りがない | `systemctl is-active squid`、`squid -k parse` | active、エラー 0 件 | PASS |
| Y27 | ディスク | `/repo` の使用率が 80% 未満 | `df /repo` | 80% 未満 | PASS（2%、1010G 中 997G 空き） |

## 2. クライアント（RHEL 8／RHEL 10.2 共通）

| ID | 分類 | 確認すること | 確認方法（要点） | 期待値 | RHEL 8 | RHEL 10.2 |
|---|---|---|---|---|---|---|
| C01 | OS | OS と releasever（情報のみ） | `/etc/redhat-release`、`/etc/dnf/vars/releasever` | — | 8.10、なし | 10.2、10.2 |
| C02 | repo 設定 | RHUI の repo がすべて無効 | `rh-cloud.repo` の `enabled=1` の数 | 0 | PASS | PASS |
| C03 | repo 設定 | Google の repo がすべて無効 | `google-cloud.repo` の `enabled=1` の数 | 0 | PASS | PASS |
| C04 | repo 設定 | 標準の repo ファイルが更新で置き換わっていない | `*.rpmsave`、`*.rpmnew` | なし | PASS | PASS |
| C05 | repo 設定 | 有効な repo がローカルの 2 つだけ | `dnf repolist --enabled` | `local-rhelN-baseos`、`local-rhelN-appstream` | PASS | PASS |
| C06 | repo 設定 | ローカル repo で署名を検証する | `local-rhelN.repo` の `gpgcheck` | 1 | PASS | PASS |
| C07 | 疎通 | Yum サーバの `repomd.xml` を取れる | `curl http://10.30.0.10/RHELN/{baseos,appstream}/repodata/repomd.xml` | 200×2 | PASS | PASS |
| C08 | 疎通 | Yum サーバのテスト用ファイルを取れる | `curl http://10.30.0.10/test/hello.txt` | 中身が取れる | PASS | PASS |
| C09 | 閉域 | RHUI に直接は届かない | `curl -m 8 https://rhui.googlecloud.com/` | タイムアウト（rc=28） | PASS | PASS |
| C10 | 閉域 | Google のパッケージサーバに直接は届かない | `curl -m 8 https://packages.cloud.google.com/` | タイムアウト（rc=28） | PASS | PASS |
| C11 | dnf | ローカル repo のメタデータを取れる | `dnf clean all` → `dnf makecache` | rc=0 | PASS | PASS |
| C12 | dnf | 更新の確認ができる | `dnf check-update` | rc=0（更新なし）または 100（更新あり） | PASS（rc=0） | PASS（rc=0） |
| C13 | dnf | 依存解決ができる（ダウンロードはしない） | `dnf --assumeno reinstall which` | `Operation aborted.` まで進む | PASS | PASS |
| C14 | GPG | rpmdb に Red Hat の release key 2 がある | `rpm -q gpg-pubkey-fd431d51` | あり | PASS | PASS |
| C15 | GPG | `gpgkey=` で指定した鍵ファイルがある | `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | あり | PASS | PASS |
| C16 | GPG | インストール済みパッケージの署名鍵が release key 2 | `rpm -qi which` の Key ID（重複を除く） | `199e2f91fd431d51` | PASS | PASS（再実行後） |
| C17（RHEL 8） | モジュール | modules.yaml が効いている | `dnf module list nginx` のストリーム数 | 6（1.14〜1.24） | PASS | — |
| C17（RHEL 10） | EUS | releasever が 10.2 に固定されている | `/etc/dnf/vars/releasever` | 10.2 | — | PASS |
| C18 | Squid | 許可したドメインは Squid 経由で取れる | `curl -x http://10.30.0.10:3128 http://download.windowsupdate.com/` | 200 | PASS | PASS |
| C19 | Squid | 許可していないドメインは拒否される | `curl -x ... https://www.example.com/` | CONNECT が 403（rc=56） | PASS | PASS |

## 3. 今回は実施しなかったテスト（パッケージのダウンロードが必要）

これらは検証の本番（[RESULTS.md](RESULTS.md) の T5〜T8）で実施済み。

| テスト | 内容 | 実施済みの検証 |
|---|---|---|
| Yum サーバ：RHUI からのダウンロード | `dnf download` → `createrepo_c` → modules.yaml の追加 | T5（RHEL 8）、T4（RHEL 10.2） |
| クライアント：更新の適用 | `dnf -y update`（gpgcheck=1 で署名検証を含む） | T7（RHEL 8：20 件）、T8（RHEL 10.2：16 件） |
| クライアント：モジュールのパッケージのインストール | `dnf install nginx`（既定ストリームが選ばれるか） | T7 |
| RHUI クライアントパッケージの更新 | 更新で repo ファイルや証明書がどうなるか | T8 |
| Yum サーバ自身の更新 | `dnf update`（RHUI から） | 未実施（`dnf check-update` で更新が出ることだけ確認） |

## 4. 定期確認に使う場合のメモ

- パッチを当てる前に C11・C12 を実行すると、Yum サーバへの疎通とメタデータの鮮度をまとめて確認できる。
- RHUI クライアントパッケージを更新したら、Y21・C04（`.rpmsave`）と Y19・C05（有効な repo）を確認する。
- Y18 は、コピーした RHEL 10 の証明書の期限と、秘密鍵との対応を確かめる。RHEL 10.2 側で証明書が入れ替わっても、このテストでは検知できない（入れ替わったかどうかは RHEL 10.2 側と比べる必要がある）。
- `ausearch` などの、標準入力を読むコマンドをスクリプトに足すときは、`</dev/null` を付けて実行する（標準入力待ちで止まるため）。
