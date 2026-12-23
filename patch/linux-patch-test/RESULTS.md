# 検証結果（第 1 段階）

- 構築: 2026-12-13 20:00 `terraform apply`（13 リソース）
- 生ログ: `scripts/logs/`（Git 管理外）

## T0. 初期状態

| 項目 | ptc-yum / ptc-cli-rhel8 | ptc-cli-rhel102 |
|---|---|---|
| イメージ | `rhel-8-v20261202` | `rhel-10-2-eus-v20261203` |
| OS | **RHEL 8.10** (Ootpa) | RHEL 10.2 (Coughlan) |
| カーネル | 4.18.0-553.191.1.el8_10 | 6.12.0-211.78.1.el10_2 |
| RHUI クライアント | `google-rhui-client-rhel8-10.1-1.noarch` | `google-rhui-client-rhel10-eus-10.4-1.x86_64` |
| repo ファイル | `rh-cloud.repo`、`google-cloud.repo`、`redhat.repo`（空） | 同左 |
| `/etc/dnf/vars/releasever` | なし（`$releasever` は `8` になる） | **`10.2`**（EUS でマイナー版を固定） |
| RHUI の URL | `https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/<repo>/os`（mirrorlist） | `https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/<repo>/os` |
| 証明書 | `sslcacert=/etc/pki/rhui/ca.crt`、`sslclientcert=/etc/pki/rhui/product/content.crt`、`sslclientkey=/etc/pki/rhui/key.pem`（root のみ読める） | 同じパス（中身は別） |
| gpgkey | `file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | 同左 |
| ディスク | ptc-yum: `/dev/sda2` **1000G**（起動時に自動拡張済み、XFS、LVM なし） | 20G |

分かったこと:

- **RHEL 8 の `rh-cloud.repo` は依頼書の記載と同じ内容**。baseos・appstream・codeready-builder・highavailability・supplementary の rpms／debug／source がすべて `enabled=1`。さらに **aarch64 用の repo も `enabled=1` で入っている**（`$basearch` を使わず、x86_64 と aarch64 を別々に定義している）。
- **RHEL 10.2 の repo 名は依頼書の RHEL10 定義（`*-eus-rhui-*`）と一致する**。Google Cloud の PAYG イメージ `rhel-10-2-eus` を使うと、この EUS 定義が標準で入る。→ 依頼書 4-1-5「PAYG の RHEL10 で EUS リポジトリは使えるか」：**EUS イメージなら使える（確認済み）**。`$releasever` は `/etc/dnf/vars/releasever` で `10.2` に固定されている。
- RHEL 10 では highavailability の repo は入っていない（baseos、appstream、codeready-builder、supplementary だけ）。
- 証明書のファイル名は RHEL 8 と 10 で同じ。つまり、同じパスに別の証明書を置く作りになっている。

## T1. RHUI の宛先と経路

| 項目 | 結果 |
|---|---|
| `rhui.googlecloud.com` | `35.190.247.88`（パブリック IP。Google のグローバル LB と思われる） |
| Cloud NAT 経由 | 届く（`repomd.xml` 200、`dnf` でメタデータ取得可） |
| 限定公開の Google アクセス（PGA） | **使えない見込み（推測）**。PGA は `*.googleapis.com` などの決められたドメインを 199.36.153.8/30 などに向ける仕組みで、`rhui.googlecloud.com` は対象のドメインに含まれない。NAT を外しての実測はしていない |

→ Yum サーバから RHUI へは、**Cloud NAT（または外部 IP、プロキシ）でインターネットに出る経路が必要**。

## T2. RHUI の認証方式（論点 4-1-1）

`ptc-yum`（RHEL 8.10）から curl で確認した。

| URL | 証明書なし | RHEL 8 の証明書あり |
|---|---|---|
| `https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/8/x86_64/baseos/os`（mirrorlist） | 200 | 200 |
| `https://rhui.googlecloud.com/pulp/content/content/dist/rhel8/rhui/8/x86_64/baseos/os/repodata/repomd.xml`（実体） | **403** | **200** |

- mirrorlist は実体の URL（`/pulp/content/content/...`）を返すだけで、証明書を見ていない。
- 実体は **TLS クライアント証明書（`/etc/pki/rhui/product/content.crt` と `key.pem`）があるときだけ 200**。
- GPG 鍵はアクセス制御に関係しない（GPG 鍵は dnf がダウンロード後にパッケージの署名を検証するときだけ使う）。
- → **依頼書の見立て「アクセス権はクライアント証明書で決まり、GPG 鍵を転送しても解決しない」は正しい（確認済み）**。

## T3. 証明書とバージョンの関係（論点 4-1-2）

### RHEL 8 の証明書で、各バージョンの `repomd.xml` を取得

| パス（`/pulp/content/content/` の後） | 証明書なし | RHEL 8 の証明書 |
|---|---|---|
| `dist/rhel8/rhui/8/x86_64/baseos/os` | 403 | **200** |
| `dist/rhel8/rhui/8/x86_64/appstream/os` | 403 | **200** |
| `dist/rhel8/rhui/8/x86_64/highavailability/os` | 403 | **200** |
| `dist/rhel8/rhui/8.8/x86_64/baseos/os` | 403 | **200** |
| `eus/rhel8/rhui/8.8/x86_64/baseos/os` | 403 | 403 |
| `e4s/rhel8/rhui/8.8/x86_64/baseos/os` | 403 | 403 |
| `dist/rhel9/rhui/9/x86_64/baseos/os` | 403 | 403 |
| `eus/rhel9/rhui/9.6/x86_64/baseos/os` | 403 | 403 |
| `dist/rhel10/rhui/10/x86_64/baseos/os` | 403 | 403 |
| `eus/rhel10/rhui/10.2/x86_64/baseos/os` | 403 | 403 |

### 証明書に書かれている許可パス（X.509 の拡張領域。`openssl x509 -text` で読める）

| 証明書 | 許可されているパス |
|---|---|
| RHEL 8（`google-rhui-client-rhel8`） | `/content/dist/rhel8/rhui/$releasever/{x86_64,aarch64}/{baseos,appstream,codeready-builder,supplementary}/{os,debug,source/SRPMS}` と `x86_64/highavailability/...`（計 27 パス） |
| RHEL 10.2 EUS（`google-rhui-client-rhel10-eus`） | `/content/eus/rhel10/rhui/$releasever/x86_64/{baseos,appstream,codeready-builder,supplementary}/{os,debug,source/SRPMS}`（計 12 パス） |

分かったこと:

- **証明書は製品（メジャーバージョン＋種別）ごと**。RHEL 8 の証明書では RHEL 9／10 のリポジトリにアクセスできない。同じ RHEL 8 でも EUS や E4S は別の証明書が必要。→ **論点 4-1-2：できない（確認済み）**。
- `$releasever` の部分はワイルドカードなので、RHEL 8 の証明書で `dist/rhel8/rhui/8.8/...` も取れる（中身が 8.8 時点で止まっているかは未確認）。
- 仮説 A（GPG 鍵を置けば RHEL 8.8 の Yum サーバで RHEL 10 も取れる）は**成り立たない**。RHEL 10 を取るには **RHEL 10 の証明書** が必要。T4（RHEL 10 の証明書を RHEL 8 に置く）は、技術的には動く可能性が高いが規約の確認が必要。

## 補足. 標準の repo 定義と RHUI クライアントパッケージ（論点 4-2-1 の材料）

| 項目 | RHEL 8 | RHEL 10.2 EUS |
|---|---|---|
| パッケージ | `google-rhui-client-rhel8-10.1-1`（**取得元は `google-compute-engine` repo**＝packages.cloud.google.com。RHUI ではない） | `google-rhui-client-rhel10-eus-10.4-1` |
| `rh-cloud.repo` の扱い | `%config`（`noreplace` ではない） | 同左 |
| 自動更新 | なし | `/etc/cron.daily/google-rhui-client-package-update`（毎日 `yum -y -q update 'google-rhui-client*'`） |
| `releasever` の固定 | なし | `/etc/dnf/vars/releasever` = `10.2`。`/usr/bin/rhui-set-release` で変更できる |

- `rh-cloud.repo` は `%config`（`noreplace` なし）なので、**RHUI クライアントパッケージが更新されると、手で `enabled=0` にした repo ファイルは新しいものに置き換わり（元のファイルは `.rpmsave`）、再び有効になる**（rpm の仕様からの推測。T8 で確認）。
- 閉域のクライアントは `google-compute-engine` repo に届かないので、ローカル repo に `google-rhui-client*` を置かない限り更新されない。RHEL 10 の cron は毎日失敗するだけ。

## 容量の実測値（RHUI の repoinfo、2026-12-13 時点、x86_64 rpms のみ・全版）

| repo | パッケージ数 | サイズ |
|---|---|---|
| RHEL 8 baseos | 26,788 | **97G** |
| RHEL 8 appstream | 50,380 | **192G** |
| RHEL 8 highavailability | 1,031 | 2.4G |
| RHEL 8 supplementary | 269 | 4.8G |

→ RHEL 8 の baseos＋appstream を全版持つと約 290GB。**依頼書の「システムディスク 300GB のみ」では、RHEL 8 だけで足りなくなる**。手動ダウンロードで必要な分だけ持つなら、ずっと小さく済む。

## 構築時のつまずき

- **初期設定の `dnf install` が IAP SSH の切断で中断した**（メモリ不足や再起動ではない）。`rh-cloud.repo` は aarch64・debug・source の repo も有効なので、メタデータの取得が多い（codeready だけで 90MB 超）。スクリプトを VM に置いてから実行し直したら完了した。
- **Squid 4 は、ACL に親子関係のドメイン（`.microsoft.com` と `.delivery.mp.microsoft.com`）を並べると起動しない**（`FATAL: Bungled squid.conf`）。`.microsoft.com` 全体は広すぎるので外した。

## T5. RHEL 8 のパッケージを手動でダウンロードしてリポジトリを作る（論点 4-3-1, 4-3-2）

手順は [scripts/rhel8-download.sh](scripts/rhel8-download.sh)（Yum サーバで実行）。

1. クライアントで `rpm -qa --qf '%{NAME}.%{ARCH}\n' | sort -u` を取る（423 件）
2. Yum サーバで、baseos と appstream の **両方を有効にして** `dnf download` で最新版を取る（415 件が該当。残りは Google のパッケージなど）
3. ファイル名で「どの repo のパッケージか」を調べて `/repo/RHEL8/baseos/Packages`、`/repo/RHEL8/appstream/Packages` に振り分け、`createrepo_c --update`
4. RHUI の AppStream のメタデータ（dnf のキャッシュ）から `modules.yaml` を取り出し、`modifyrepo_c --mdtype=modules` で追加

| 項目 | 結果 |
|---|---|
| 所要時間 | 約 1〜2 分（クライアント 1 台分、438〜480 ファイル） |
| 容量 | baseos 1.1G、appstream 42M（クライアント 1 台分の最新版だけ） |
| httpd での公開 | `http://10.30.0.10/RHEL8/appstream/repodata/repomd.xml` → 200 |

つまずいたこと（手順に反映済み）:

- **`dnf download --resolve` を repo ごとに実行すると、依存先が別の repo にあるときに失敗する**（例：nginx の依存 libxslt）。→ 両方の repo を有効にしてまとめてダウンロードし、後で振り分ける。
- **`--resolve` は「Yum サーバに入っていない依存」しか取らない**。Yum サーバには perl が入っていたので、nginx の perl 依存がダウンロードされず、クライアントでのインストールが失敗した。→ `--alldeps` を付ける（クライアントに既にあるものも取るので量は増える）。
- `createrepo_c --update` は、既存の `modules.yaml` を引き継ぐ（再実行しても消えない）。ただし modules.yaml は RHUI の最新のものに入れ替えないと、新しいモジュールのビルドが載らない。
- `modifyrepo_c` には `-q` オプションがない。

## T7. クライアント RHEL 8 をローカル repo だけで更新する（論点 4-2-1〜4, 4-3-1）

手順は [scripts/client-rhel8-local-repo.sh](scripts/client-rhel8-local-repo.sh)。

- `rh-cloud.repo` と `google-cloud.repo` を `enabled=0` にする（ファイルは残す）
- ローカル repo は **専用ファイル** `/etc/yum.repos.d/local-rhel8.repo` に書く。**repo（baseos、appstream）ごとに baseurl を分ける**。`gpgcheck=1`、`gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release`（OS に元からある鍵）

| 確認 | 結果 |
|---|---|
| `dnf repolist` | ローカルの 2 repo だけ |
| `dnf check-update` | 20 件の更新（glibc、systemd、kernel など）が出た |
| `dnf -y update` | 成功（gpgcheck=1 で署名検証も通った）。更新後の `check-update` は 0 件 |
| `dnf module list nginx` | modules.yaml を入れた repo では全ストリーム（1.14〜1.24）が見える |
| `dnf install nginx`（試験用パッケージ） | `--alldeps` で取り直した後は成功（既定ストリーム 1.14） |

> nginx は、AppStream の「モジュール」（1 つのパッケージに複数のストリームがあるもの）の動きを確かめるための**試験用パッケージ**。Yum サーバの公開は httpd で行っている。検証後にクライアントから削除した。

### modules.yaml がない repo の動き（論点 4-3-1）

`createrepo_c` だけで作った（modules.yaml なしの）repo と、modules.yaml を入れた repo を比べた。どちらにも nginx の 1.14 と 1.24（別ストリーム）のパッケージを置いた。

| ケース | modules.yaml あり | modules.yaml なし |
|---|---|---|
| nginx:1.14 を有効にしているクライアント | 1.14 だけが候補。1.24 は出ない | 1.14 だけが候補（クライアントの `/var/lib/dnf/modulefailsafe/nginx:1.14:x86_64.yaml` で絞り込まれる。`dnf module list` には `@modulefailsafe` と出る） |
| モジュールを一度も有効にしていないクライアント | 既定ストリーム **1.14** を選ぶ（`Enabling module streams: nginx 1.14`） | **一番新しい 1.24 を選ぼうとする**（既定ストリームを無視）。今回は依存不足で失敗した |

- **2026-12-23 追記（T12）**：モジュールを有効にしていないクライアントで依存がそろっていると、dnf は新しいストリームを選んだ後、`No available modular metadata for modular package` のエラーで**インストールを拒否する**（互換 OS で確認）。下の「意図しないストリームに上がる」は、候補の選択までの話で、実際には入らない。
- → **modules.yaml は必須**。ないと、モジュールのパッケージが普通のパッケージとして扱われ、**意図しないストリームに上がる**おそれがある。
- 有効にしたストリームの更新も、failsafe の情報（インストールしたときのビルドの一覧）にない新しいビルドは隠される可能性が高い（推測。同じストリームの新しいビルドがなく、実測できなかった）。
- reposync を使わない場合は、RHUI の AppStream の modules.yaml を `modifyrepo_c --mdtype=modules` で入れる（T5 の手順 4）。

## T9. Squid（WSUS 用プロキシの候補）

クライアント RHEL 8 から `curl -x http://10.30.0.10:3128` で確認した。

| 宛先 | 結果 | squid のログ |
|---|---|---|
| `http://download.windowsupdate.com/` | 200 | `TCP_MISS/200` |
| `https://www.update.microsoft.com/` | 302 | `TCP_TUNNEL/200 CONNECT` |
| `https://go.microsoft.com/` | 302 | `TCP_TUNNEL/200 CONNECT` |
| `https://www.example.com/` | 拒否 | `TCP_DENIED/403` |
| `https://rhui.googlecloud.com/` | 拒否 | `TCP_DENIED/403` |
| `https://www.microsoft.com/`（ACL 外） | 拒否 | `TCP_DENIED/403` |
| プロキシなしで `https://www.example.com/` | タイムアウト（閉域） | — |

## T4. RHEL 10.2 の証明書を Yum サーバ（RHEL 8）に置いて RHEL 10 を取る（論点 4-1-3）

ユーザーの承認を得て実施した（2026-12-13）。**技術的に可能かの確認であり、規約上許されるかは別の話**（後述）。

### 置き方（「リネームして別の場所に置く」構成）

証明書のファイル名は RHEL 8 と RHEL 10 で同じ（`/etc/pki/rhui/...`）。同じ場所に置くと RHEL 8 用を上書きしてしまうので、別ディレクトリに置く。

| 種類 | RHEL 8（元から） | RHEL 10（今回追加） |
|---|---|---|
| repo 定義 | `/etc/yum.repos.d/rh-cloud.repo` | `/etc/yum.repos.d/rh10-rh-cloud.repo`（[scripts/yum-server-rhel10-repo.sh](scripts/yum-server-rhel10-repo.sh) で作る） |
| 証明書・秘密鍵・CA | `/etc/pki/rhui/{ca.crt,key.pem,product/content.crt}` | `/etc/pki/rhui-rhel10/{ca.crt,key.pem,content.crt}`（600、root） |
| GPG 鍵 | `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10` |

repo 定義で変えたところ:

- **`$releasever` を使わず `10.2` を直接書く**（RHEL 8 上では `$releasever` が `8` に展開されるため）。例：`mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/10.2/x86_64/baseos/os`
- `sslcacert`／`sslclientcert`／`sslclientkey` を `/etc/pki/rhui-rhel10/` に向ける
- **`enabled=0`**。普段の `dnf update`（Yum サーバ自身の更新）で RHEL 10 の repo が混ざらないようにし、ダウンロードのときだけ `--enablerepo` で使う
- 実際に使ったのは baseos と appstream だけ（rpms のみ）

### 結果

| 確認 | 結果 |
|---|---|
| RHEL 8 の dnf 4.7.0 で RHEL 10 のメタデータを読めるか | **読める**（`repoinfo`：baseos 7,862 件／55G、appstream 15,188 件／67G。メタデータは gzip で、RHEL 8 の librepo で問題なし） |
| RHEL 8 のモジュール情報で RHEL 10 のパッケージが隠されるか | **隠されない**（`--disablerepo='*'` で RHEL 8 の repo を外した場合。`module_hotfixes=1` の有無で件数が同じ 5,643） |
| クライアント 10.2 のパッケージをダウンロード | **できた**。432 件中 424 件、約 1 分、baseos 530M＋appstream 163M（[scripts/rhel10-download.sh](scripts/rhel10-download.sh)） |
| RHEL 8 の `createrepo_c` 0.17 で作った repo を RHEL 10 のクライアントが読めるか | 読める（T8） |

→ **論点 4-1-3：技術的にはできる（確認済み）**。必要なのは GPG 鍵ではなく **RHEL 10 の証明書と秘密鍵**。

### 注意点（運用・規約）

- **規約上の扱いは未確認（推測：問題になる可能性が高い）**。PAYG の RHUI 証明書は、その製品のライセンス料を払っているインスタンスで使う前提のもの。RHEL 8 のインスタンスに RHEL 10 の証明書を置いて使うのは、その前提から外れる。採用する前に Google Cloud／Red Hat に確認するべき。
- **秘密鍵 `key.pem` を別のサーバにコピーすることになる**。漏れると、誰でも RHEL 10 EUS のコンテンツを取れてしまう。
- **証明書は RHUI クライアントパッケージの更新で入れ替わる**（T8 で確認）。コピーした古い証明書は今は使えているが、いずれ失効・無効化されたら、取り直してコピーし直す運用が必要になる。

## T6. RHEL 10 のパッケージ署名を RHEL 8 の rpm で検証できるか（論点 4-1-4）

Yum サーバ（rpm 4.14.3）で、一時的な rpm データベース（`--dbpath`）を使って確認した。

### RHEL 10 の鍵ファイル（`RPM-GPG-KEY-redhat-release`、20KB）に入っている鍵

| 鍵 | 形式 | RHEL 8 の rpm に取り込めるか |
|---|---|---|
| release key 2（`fd431d51`、RSA、2009 年） | V4 | **できる**（RHEL 8 にも元から入っている鍵） |
| auxiliary key 3（`5a6340b3`、RSA、2022 年） | V4 | できる |
| release key 4（`05707a62`、2025 年） | **V6** | **できない**（`warning: Unsupported version of key: V6`。RHEL 8 の gpg 2.2 も読めない） |

### RHEL 10.2 のパッケージの署名

| パッケージ | 署名 | RHEL 8 の rpm -K（鍵あり） | 鍵なし |
|---|---|---|---|
| bash、glibc、kernel-core、openssl-libs、systemd | `RSA/SHA256, Key ID 199e2f91fd431d51`（＝release key 2） | `digests signatures OK`（`Header V4 RSA/SHA256 Signature, key ID fd431d51: OK`） | `SIGNATURES NOT OK` |

- → **論点 4-1-4：今の RHEL 10.2 のパッケージは、RHEL 8 の rpm でも検証できる（確認済み）**。RHEL 8 と RHEL 10 で同じ release key 2 を使っているため。
- release key 4（V6）は RHEL 8 では扱えない。今後 Red Hat が release key 4（V6）だけで署名したパッケージを出すと、**RHEL 8 の Yum サーバではそのパッケージの署名を検証できない**（推測）。ただし Yum サーバはダウンロードするだけで、インストールはしない。`dnf download` は署名を検証しないので、ダウンロード自体は止まらない。検証はクライアント（RHEL 10）が行う。
- Yum サーバで署名を検証したい（`rpm -K` でチェックしてから公開したい）場合は、この点が将来の制約になる。

## T8. クライアント 10.2 をローカル repo だけで更新する（論点 4-2-1）

手順は [scripts/client-rhel10-local-repo.sh](scripts/client-rhel10-local-repo.sh)（RHEL 8 と同じ方式）。

| 確認 | 結果 |
|---|---|
| `dnf repolist` | ローカルの 2 repo だけ |
| `dnf check-update` | 16 件（kernel 6.12.0-211.80.1.el10_2、rpm 4.19.1.1-23.el10_2.5、glib2 など） |
| `dnf -y update`（gpgcheck=1） | 成功。更新後の `check-update` は 0 件 |

### RHUI クライアントパッケージの更新で `rh-cloud.repo` が元に戻るか

Yum サーバで Google の repo（`google-compute-engine-el10-x86_64-stable`）から `google-rhui-client-rhel10-eus-10.5-1` を取り、ローカル repo 経由でクライアント（10.4-1）を更新した。

| 確認 | 結果 |
|---|---|
| 更新前の `rh-cloud.repo` | `enabled=0` に変えてあるので `rpm -V` で `..5....T. c`（変更あり） |
| 10.4 と 10.5 の `rh-cloud.repo` の中身 | **同じ**（sha256 `ae75a92b2894…`） |
| 更新後 | **`rh-cloud.repo` は上書きされず、`enabled=0` のまま**。`.rpmsave`／`.rpmnew` もできなかった |
| 証明書・秘密鍵 | **入れ替わった**（`content.crt`：シリアル `…B9C4`→`…B9CB`、有効期限 2053-03→2053-10。`key.pem` も変わった） |
| 古い証明書（10.4）で RHUI にアクセス | 200（まだ使える） |

- `%config`（noreplace なし）の rpm の動きどおり。**パッケージ側の repo ファイルの中身が変わったときだけ**、手で変えたファイルは `.rpmsave` に退避され、新しいファイル（`enabled=1`）が置かれる。今回は中身が同じだったので残った。
- → **論点 4-2-1：`enabled=0` は、RHUI クライアントパッケージの更新で元に戻ることがある**（Google が repo ファイルの中身を変えた版を出したとき）。対策の候補：
  - 閉域のクライアントには `google-rhui-client*` を配らない（ローカル repo に置かない。`/etc/dnf/dnf.conf` に `excludepkgs=google-rhui-client*` を書く）
  - または、更新後に `enabled=0` を確認・再設定する手順（Ansible など）を入れる
  - ローカル repo は専用ファイル（`local-rhel*.repo`）に書いているので、そちらは上書きされない
- RHEL 10 の `/etc/cron.daily/google-rhui-client-package-update` は、閉域ではローカル repo に該当パッケージがない限り何もしない。

## T10. システムディスクのオンライン拡張（論点 4-3-3）

再起動せずに 1000GB → 1010GB にした（試験のため +10GB だけ）。

```bash
# ローカル端末
gcloud compute disks resize ptc-yum --size=1010GB --zone=asia-northeast1-a
# Yum サーバ（root）
echo 1 > /sys/class/block/sda/device/rescan   # OS にディスクサイズの変更を認識させる（今回は不要だったが念のため）
dnf -y install cloud-utils-growpart           # RHEL 8 のイメージには入っていない
growpart /dev/sda 2                           # パーティション 2（/）を広げる
xfs_growfs /                                  # XFS を広げる
```

| 確認 | 結果 |
|---|---|
| resize 直後の `lsblk` | ディスク 1010G、`sda2` は 999.8G のまま |
| `growpart /dev/sda 2` | `CHANGED: partition=2 ... new: size=2117711839` |
| `xfs_growfs /` | `data blocks changed from 262092300 to 264713979` |
| `df -h /` | **1010G**（再起動なし） |
| Terraform | `yum_boot_disk_gb` を 1010 に変えたら `No changes`。1000 のままだと plan に `size = 1010 -> 1000` が出る（ディスクは縮小できないので apply は失敗する）。**拡張したら変数も合わせる** |

- 構成は GPT、`/boot/efi`＋`/`（XFS、LVM なし）。初回起動時は `google-disk-expand` が自動で 20GB→1000GB に広げていた（T0）。
- `growpart` は RHEL 8 のイメージに入っていない。Yum サーバは RHUI から入れられるが、閉域のクライアントで拡張するときはローカル repo に置くか、再起動して `google-disk-expand` に任せる。

## 補足. ユーザー提示の設定との比較（2026-12-13）

| 提示の設定 | 検証環境の実際 | 判定 |
|---|---|---|
| Yum サーバの `httpd.conf` の DocumentRoot を `/var/www/html` → `/repo` | `httpd.conf` は `/var/www/html` のまま。`/etc/httpd/conf.d/repo.conf` に `DocumentRoot "/repo"` を書いて上書き。`httpd -S` の `Main DocumentRoot: "/repo"` | 結果は同じ（方法が違う） |
| RHEL 8 の格納場所 `/repo/RHEL8`、RHEL 10 の格納場所 `/repo/RHEL10` | そのとおり。さらに repo ごとに `/repo/RHEL8/{baseos,appstream}/`、`/repo/RHEL10/{baseos,appstream}/` に分け、それぞれに `Packages/` と `repodata/` がある | 一致（下に repo ごとのディレクトリあり） |
| クライアントの `google-cloud.repo` に `[local-repo]`、`baseurl=http://<IP>/RHEL8`、`gpgcheck=1`、`enabled=1` を追記 | 別ファイル `local-rhel8.repo` に、baseos と appstream を分けて定義。`gpgkey=` も書いている | **違う**（下の試験結果） |

クライアント RHEL 8 で、提示の設定を一時ファイル（`zz-test.repo`）に書いて試した（試験後に削除）。

| 設定 | 結果 |
|---|---|
| `baseurl=http://10.30.0.10/RHEL8`（提示のとおり） | **失敗**：`Cannot download repodata/repomd.xml: All mirrors were tried`。`/repo/RHEL8/repodata/` はない（404）。`repodata/` は `/repo/RHEL8/baseos/` と `/repo/RHEL8/appstream/` の下にある |
| `baseurl=http://10.30.0.10/RHEL8/baseos`、`gpgkey` なし、`gpgcheck=1` | 成功（`dnf reinstall which` が完了）。rpmdb に Red Hat の release key 2（`fd431d51`）が元から入っているため、`gpgkey=` がなくても署名を検証できた |

- `/repo/RHEL8` を 1 つの repo にしたいなら、Yum サーバで `/repo/RHEL8` を対象に `createrepo_c` を実行すればよい。ただし AppStream の modules.yaml も同じ repodata に入れる必要がある（未検証）。
- `gpgkey=` は省略しても動く。ただし rpmdb に鍵がないとき（鍵を消した、別の鍵で署名されたパッケージなど）は失敗するので、明示しておく方が確実。
- `google-cloud.repo` への追記は、google-compute-engine のパッケージ更新でファイルが置き換わると消えることがある（推測）。専用ファイルを推奨する。

## 補足. SELinux の設定は必要か（2026-12-13）

Yum サーバ（SELinux：**Enforcing**、targeted ポリシー。GCE の RHEL 8 イメージの既定）で、`/repo` のラベルを変えて httpd の応答を見た。試験後は元に戻した。

| 状態 | `/repo` のファイルのラベル | `repomd.xml` の応答 |
|---|---|---|
| 設定あり（`semanage fcontext -a -t httpd_sys_content_t '/repo(/.*)?'` ＋ `restorecon -R /repo`） | `httpd_sys_content_t` | **200** |
| 設定なし（fcontext を消して `restorecon`） | **`default_t`**（`/` 直下に作ったディレクトリの既定） | **403** |
| 設定なし＋SELinux を Permissive | `default_t` | 200 |
| `/tmp` で作ったファイルを `/repo` に `mv` | `user_tmp_t`（ラベルを引き継ぐ） | 200 |
| `/tmp` から `/repo` に `cp` | `httpd_sys_content_t`（コピー先のラベルになる） | 200 |

403 のときの監査ログ：

```
denied { read } for comm="httpd" name="repomd.xml" scontext=system_u:system_r:httpd_t:s0 tcontext=unconfined_u:object_r:default_t:s0
```

- → **SELinux が Enforcing なら、この設定は必須**。`/repo` のように `/` 直下に作ったディレクトリは `default_t` になり、httpd は読めない（403）。`/var/www/html` の下なら最初から `httpd_sys_content_t` なので不要。
- `semanage fcontext` は「このパスにはこのラベルを付ける」という規則の登録で、再起動や `restorecon` でも消えない。`chcon` だけで付けると、`restorecon` やファイルシステムのラベルの付け直しで `default_t` に戻る。
- `/tmp` から `mv` したファイル（`user_tmp_t`）は今回 200 だった。ただし、ほかの場所（ホームディレクトリなど）から `mv` すると別のラベルを引き継ぐので、パッケージを置いたら `restorecon -R /repo` を実行する（ダウンロードスクリプトでは実行している）。
- SELinux を Disabled／Permissive にしている環境なら不要。ただし、SELinux を無効にすることは推奨しない。
- 試験中の失敗：`ausearch` は標準入力が端末でないと標準入力を読みに行って止まる。スクリプトの中で使うときは `ausearch --input-logs` を付ける。このため試験が約 6 分止まり、その間 `/repo` が `default_t`（クライアントからは 403）のままだった。試験の後で元に戻したことを確認済み（`httpd_sys_content_t`、200）。

## T12. reposync のメタデータの作り方とモジュール（2026-12-23、互換 OS）

`docs/yum-repo-metadata.md` の 2 つの構成を、ローカルの Docker（AlmaLinux 8.10、dnf 4.7.0、createrepo_c 0.17.7）で比べた。GCP の VM と RHUI は使っていない。対象は tree、logrotate、redis だけ。スクリプトは [setup](scripts/repo-metadata-test-setup.sh) と [case](scripts/repo-metadata-test-case.sh)。

| 操作 | 親ディレクトリで `createrepo_c` | `--download-metadata` | `--download-metadata` の後で repo ごとに `createrepo_c` |
|---|---|---|---|
| `dnf install tree` | 成功 | 成功 | 成功 |
| `dnf install redis` | **失敗**（`No available modular metadata for modular package`） | 成功（5.0.3） | 成功（5.0.3） |
| `dnf module install redis:6` | **失敗**（`missing groups or modules`） | 成功（6.2.24） | 成功（6.2.24） |
| メタデータ | modules／group／updateinfo なし | すべてあり | modules だけ残り、group／updateinfo は消える |

- `reposync` は repo ID をそのままディレクトリ名にする。
- `--download-metadata` で一部の RPM だけを置くと、メタデータにあって実体のないパッケージは 404 で失敗する。
- まとめ：[20261223/05-yum-repo-metadata.md](20261223/05-yum-repo-metadata.md)

## T13. EUS と標準の両方を配る Yum サーバと、クライアントの固定（2026-12-23、実機）

`/repo/rhel10/{eus/10.2,dist/10.2,dist/10}` を作り（[yum-server-rhel10-multi.sh](scripts/yum-server-rhel10-multi.sh)）、クライアントの `baseurl` に `$releasever` を入れて確かめた（[client-rhel10-minor-matrix.sh](scripts/client-rhel10-minor-matrix.sh)）。詳細は [20261223/06-dual-repo-verification.md](20261223/06-dual-repo-verification.md)。

| 固定 | 参照先 | 候補 |
|---|---|---|
| 10.2 | `eus/$releasever` | 32 件（すべて el10_2）。適用・再起動後も 10.2 |
| 10.2 | `dist/$releasever` | **0 件**（終了コード 0） |
| 10.2 | `dist/10` 直書き | 215 件（10.3。固定は効かない） |
| なし | `dist/$releasever` | 215 件（10.3）。適用・再起動して 10.3 で正常に起動 |
| なし | `eus/$releasever` | 404 で失敗 |
| 10.3 | `dist/$releasever` | 404 で失敗（ディレクトリなし） |
| 10.2 | `eus/$releasever`＋`dist/$releasever` | 32 件 |
| 10.2 | `eus/$releasever`＋`dist/10` | 215 件（10.3 に上がる） |

- 0 件は取り漏れではない：RHUI の標準 10.2 全体（22,127 件）にも、EUS で新しくなった 66 件は 1 件もない。標準 10.2 のビルドは 2026-11-06 が最後。
- 10.3 にした後で EUS 10.2 に固定し直しても、10.2 には戻らない。
- T12 の内容を RHUI の RHEL 8 とクライアント RHEL 8 で確かめ、同じ結果だった（親で `createrepo_c`：redis は拒否。`--download-metadata`：redis 5 と 6 が入る。`rhui-` なしの baseurl は 404）。
