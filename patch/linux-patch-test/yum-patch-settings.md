# Yum パッチ配信構成：バージョン・ファイル配置・設定値のまとめ

第 1 段階の検証（2026-12-13）で実際に構築・確認した値。詳しい経緯と根拠は [RESULTS.md](RESULTS.md)。

> **RHEL 8 のマイナー版について**：Google Cloud の RHEL 8.8 の公開イメージは SAP 版しかないため、検証は通常の `rhel-8` イメージ（**8.10**）で行った。お客様環境（8.8）との違いは §8 に書いた。

## 1. サーバ一覧とバージョン

| 項目 | Yum/Squid サーバ `ptc-yum` | クライアント `ptc-cli-rhel8` | クライアント `ptc-cli-rhel102` |
|---|---|---|---|
| イメージ | `rhel-cloud/rhel-8`（`rhel-8-v20261202`） | 同左 | `rhel-cloud/rhel-10-2-eus`（`rhel-10-2-eus-v20261203`） |
| OS | RHEL 8.10 (Ootpa) | RHEL 8.10 (Ootpa) | RHEL 10.2 (Coughlan) |
| カーネル（起動時） | 4.18.0-553.191.1.el8_10 | 4.18.0-553.191.1.el8_10（更新で 553.197.1 を導入） | 6.12.0-211.78.1.el10_2（更新で 211.80.1 を導入） |
| dnf / rpm | dnf 4.7.0 / rpm 4.14.3 | dnf 4.7.0 / rpm 4.14.3 | dnf 4.20.0 / rpm 4.19.1.1 |
| RHUI クライアント | `google-rhui-client-rhel8-10.1-1` | 同左 | `google-rhui-client-rhel10-eus`（10.4-1 → 検証で 10.5-1 に更新） |
| ライセンス（PAYG） | RHEL 8 | RHEL 8 | RHEL 10 ＋ RHEL 10 EUS |
| 主なソフト | httpd 2.4.37、squid 4.15、createrepo_c 0.17.7 | — | — |
| マシンタイプ | e2-standard-2（2 vCPU / 8GB） | e2-medium | e2-medium |
| ディスク | 1010GB pd-standard（XFS、LVM なし）。詳しくは [disk_size.md](disk_size.md) | 20GB pd-balanced | 20GB pd-balanced |
| サブネット / IP | `ptc-svc-subnet` 10.30.0.0/24 / **10.30.0.10**（固定） | `ptc-client-subnet` 10.30.1.0/24 / 10.30.1.2 | 同左 / 10.30.1.3 |
| インターネット | Cloud NAT 経由で出られる | 出られない（閉域） | 出られない（閉域） |

`/etc/dnf/dnf.conf` は 3 台とも既定のまま：`gpgcheck=1`、`installonly_limit=3`、`clean_requirements_on_remove=True`、`best=True`、`skip_if_unavailable=False`。

## 2. ネットワーク（Terraform）

| リソース | 設定 | 目的 |
|---|---|---|
| VPC `ptc-vpc` | カスタムモード | default VPC（0.0.0.0/0 の SSH/RDP 許可あり）を使わない |
| `ptc-svc-subnet` 10.30.0.0/24 | 限定公開の Google アクセス：有効 | Yum/Squid サーバ |
| `ptc-client-subnet` 10.30.1.0/24 | 限定公開の Google アクセス：無効 | クライアント（閉域） |
| Cloud NAT `ptc-nat` | **svc サブネットだけ**に適用 | Yum サーバから RHUI（`rhui.googlecloud.com` = 35.190.247.88）へ出る。Cloud NAT はサブネット単位でしか絞れないので、サブネットを分けた |
| FW `ptc-allow-iap-ssh` | 35.235.240.0/20 → tcp:22 | IAP 経由の SSH |
| FW `ptc-allow-client-to-yum` | 10.30.1.0/24 → tag `ptc-yum`、tcp:80, 3128 | httpd と squid |
| FW `ptc-client-allow-internal-egress` | tag `ptc-client` → 10.30.0.0/24, 10.30.1.0/24、優先度 1000 | VPC 内だけ許可 |
| FW `ptc-client-deny-all-egress` | tag `ptc-client` → 0.0.0.0/0 を拒否、優先度 65000 | 閉域化 |
| VM メタデータ | `enable-oslogin=FALSE`、`block-project-ssh-keys=TRUE`、`ssh-keys` | gmail アカウントは OS Login を使えないため |

## 3. Yum サーバのファイル配置

| パス | 内容 | 備考 |
|---|---|---|
| `/etc/yum.repos.d/rh-cloud.repo` | RHEL 8 の RHUI repo 定義（RHUI クライアントパッケージのもの） | 27 repo（x86_64 と aarch64 の baseos／appstream／codeready-builder／supplementary、x86_64 の highavailability。それぞれ rpms／debug／source）がすべて `enabled=1` |
| `/etc/pki/rhui/{ca.crt,key.pem,product/content.crt}` | RHEL 8 の RHUI 証明書・秘密鍵・CA | 600、root |
| `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | RHEL 8 の GPG 鍵 | release key 2 など |
| `/etc/yum.repos.d/rh10-rh-cloud.repo` | **RHEL 10.2 EUS 用の repo 定義（追加）** | `enabled=0`。§4 を参照 |
| `/etc/pki/rhui-rhel10/{ca.crt,key.pem,content.crt}` | **RHEL 10.2 の RHUI 証明書・秘密鍵・CA（クライアント 10.2 からコピー）** | 600、root。ファイル名が RHEL 8 と同じなのでディレクトリを分けた |
| `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10` | RHEL 10 の GPG 鍵（コピー） | 鍵 3 本。release key 4（V6）は RHEL 8 の rpm では取り込めない |
| `/repo/RHEL8/{baseos,appstream}/` | RHEL 8 のローカル repo（`Packages/` と `repodata/`） | appstream には `modules.yaml` を入れる |
| `/repo/RHEL10/{baseos,appstream}/` | RHEL 10.2 のローカル repo | モジュールなし |
| `/repo/RHEL9/` | 将来用（空） | |
| `/repo/keys/` | クライアント配布用の GPG 鍵のコピー | |
| `/etc/httpd/conf.d/repo.conf` | httpd の公開設定 | §5 |
| `/etc/squid/squid.conf` | squid の設定 | §6 |

## 4. RHUI の repo 定義（Yum サーバ）

| 項目 | RHEL 8（`rh-cloud.repo`、標準のまま） | RHEL 10.2 EUS（`rh10-rh-cloud.repo`、追加） |
|---|---|---|
| repo ID の例 | `rhui-rhel-8-for-x86_64-baseos-rhui-rpms` | `rhui-rhel-10-for-x86_64-baseos-eus-rhui-rpms` |
| mirrorlist | `https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/baseos/os` | `https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/`**`10.2`**`/x86_64/baseos/os` |
| `$releasever` | `8`（`/etc/dnf/vars/releasever` なし） | **使わずに `10.2` を直接書く**（RHEL 8 上では `8` に展開されるため） |
| enabled | 1 | **0**（ダウンロードのときだけ `--enablerepo`） |
| gpgcheck / gpgkey | 1 / `file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | 1 / `file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10` |
| sslcacert | `/etc/pki/rhui/ca.crt` | `/etc/pki/rhui-rhel10/ca.crt` |
| sslclientcert | `/etc/pki/rhui/product/content.crt` | `/etc/pki/rhui-rhel10/content.crt` |
| sslclientkey | `/etc/pki/rhui/key.pem` | `/etc/pki/rhui-rhel10/key.pem` |
| 証明書で許可されるパス | `/content/dist/rhel8/rhui/$releasever/...`（27 パス） | `/content/eus/rhel10/rhui/$releasever/x86_64/...`（12 パス） |

### 4.1 repo ごとの有効／無効（Yum サーバ）

凡例：

- **推奨**：`enabled=` に書いておく値
- **運用フラグ**：
  - 🔁 **一時有効**：ファイルは `enabled=0` のまま。必要なときだけ `dnf --enablerepo=<ID>` で使う（ファイルは書き換えない）
  - ⚙️ **要判断**：お客様のサーバ構成によって、取得対象に入れるかを決める
  - ⛔ **常に無効**：有効にしてはいけない
  - ⚠️ **再確認**：RHUI クライアントパッケージの更新で `enabled=1` に戻ることがある（§7 の注意を参照）
- **検証時**：今回の検証環境の実際の値

なぜ使わない repo を無効にするか：

- `dnf.conf` が `skip_if_unavailable=False` なので、有効な repo が 1 つでも取れないと `dnf` 全体が失敗する。
- 有効な repo の数だけメタデータを取る。初期設定では、aarch64・debug・source のメタデータまで取り、時間がかかって IAP の SSH が切れた（RESULTS の「構築時のつまずき」）。

#### RHEL 8：`/etc/yum.repos.d/rh-cloud.repo`（27 repo）

| repo ID | 種類 | サイズ（全版） | 検証時 | **推奨** | 運用フラグ | 理由・補足 |
|---|---|---|---|---|---|---|
| `rhui-rhel-8-for-x86_64-baseos-rhui-rpms` | x86_64 rpms | 97G | 1 | **1** | ⚠️ | Yum サーバ自身の更新と、クライアント用のダウンロード元 |
| `rhui-rhel-8-for-x86_64-appstream-rhui-rpms` | x86_64 rpms | 192G | 1 | **1** | ⚠️ | 同上。modules.yaml の取得元（dnf のキャッシュから取り出す） |
| `rhui-codeready-builder-for-rhel-8-x86_64-rhui-rpms` | x86_64 rpms | 264G | 1 | **0** | 🔁⚙️ | 開発用パッケージ。クライアントが使うときだけ一時有効にして取得する |
| `rhui-rhel-8-for-x86_64-highavailability-rhui-rpms` | x86_64 rpms | 2.4G | 1 | **0** | 🔁⚙️ | Pacemaker などの HA 構成のクライアントがあるときだけ取得する。通常の RHUI 証明書で取れる（200）ことは確認済み |
| `rhui-rhel-8-for-x86_64-supplementary-rhui-rpms` | x86_64 rpms | 4.8G | 1 | **0** | 🔁⚙️ | 追加のライセンス制約付きパッケージ（一部の Java など）。使うクライアントがあるときだけ |
| `rhui-rhel-8-for-x86_64-baseos-rhui-debug-rpms` | x86_64 debug | 287G | 1 | **0** | 🔁 | 障害解析で debuginfo が要るときだけ |
| `rhui-rhel-8-for-x86_64-appstream-rhui-debug-rpms` | x86_64 debug | 501G | 1 | **0** | 🔁 | 同上 |
| `rhui-codeready-builder-for-rhel-8-x86_64-rhui-debug-rpms` | x86_64 debug | 364G | 1 | **0** | 🔁 | 同上 |
| `rhui-rhel-8-for-x86_64-highavailability-debug-rhui-rpms` | x86_64 debug | 0.4G | 1 | **0** | 🔁 | 同上 |
| `rhui-rhel-8-for-x86_64-supplementary-rhui-debug-rpms` | x86_64 debug | 0 | 1 | **0** | 🔁 | 同上（中身なし） |
| `rhui-rhel-8-for-x86_64-baseos-rhui-source-rpms` | x86_64 source | 74G | 1 | **0** | 🔁 | ソースが要るときだけ |
| `rhui-rhel-8-for-x86_64-appstream-rhui-source-rpms` | x86_64 source | 462G | 1 | **0** | 🔁 | 同上 |
| `rhui-codeready-builder-for-rhel-8-x86_64-rhui-source-rpms` | x86_64 source | 3.0G | 1 | **0** | 🔁 | 同上 |
| `rhui-rhel-8-for-x86_64-highavailability-source-rhui-rpms` | x86_64 source | 5.6G | 1 | **0** | 🔁 | 同上 |
| `rhui-rhel-8-for-x86_64-supplementary-rhui-source-rpms` | x86_64 source | 0.01G | 1 | **0** | 🔁 | 同上 |
| `rhui-rhel-8-for-aarch64-baseos-rhui-rpms` ほか aarch64 の 12 repo（baseos／appstream／supplementary／codeready-builder × rpms／debug／source） | aarch64 | — | 1 | **0** | ⛔ | x86_64 の環境では使わない。`$basearch` を使わずに定義されているので、x86_64 でも有効のままだとメタデータを取りに行く |

aarch64 の 12 repo の ID：

- `rhui-rhel-8-for-aarch64-{baseos,appstream,supplementary}-rhui-rpms`
- `rhui-rhel-8-for-aarch64-{baseos,appstream,supplementary}-debug-rhui-rpms`
- `rhui-rhel-8-for-aarch64-{baseos,appstream,supplementary}-source-rhui-rpms`
- `rhui-codeready-builder-for-rhel-8-aarch64-rhui-{rpms,debug-rpms,source-rpms}`

推奨の設定コマンド（Yum サーバ）：

```bash
# いったん全部無効にして、x86_64 の baseos と appstream（rpms）だけ有効にする
sudo dnf config-manager --set-disabled 'rhui-*'
sudo dnf config-manager --set-enabled rhui-rhel-8-for-x86_64-baseos-rhui-rpms rhui-rhel-8-for-x86_64-appstream-rhui-rpms
# 一時有効の例（codeready-builder から取るとき）
sudo dnf --enablerepo=rhui-codeready-builder-for-rhel-8-x86_64-rhui-rpms download --destdir ... <パッケージ>
```

`dnf config-manager` も `rh-cloud.repo` を書き換えるので、RHUI クライアントパッケージの更新で元に戻ることがある（⚠️）。更新後に `dnf repolist` で確認する。

**確認済み（2026-12-13）**：検証環境の Yum サーバに上のコマンドを適用し、`google-cloud-sdk` も無効にした。

| 確認 | 結果 |
|---|---|
| 適用後の `enabled=1` の数 | `rh-cloud.repo` 2、`rh10-rh-cloud.repo` 0 |
| `dnf repolist` | `google-compute-engine` と x86_64 の baseos・appstream（rpms）の 3 つだけ |
| `dnf makecache` | 1 分 36 秒で完了（appstream のメタデータの処理が大半） |
| `dnf check-update` | Yum サーバ自身の更新（glib2、glibc など）が出る |
| 一時有効 | `--enablerepo=rhui-codeready-builder-for-rhel-8-x86_64-rhui-rpms` で codeready-builder が使えた |
| 手動ダウンロードのスクリプト | 影響なし（`--disablerepo='*' --enablerepo=...` で repo を指定しているため） |

表の「検証時」の列は、この適用より前の値。

#### RHEL 10.2 EUS：`/etc/yum.repos.d/rh10-rh-cloud.repo`（Yum サーバに追加したもの）

| repo ID | 種類 | サイズ（全版） | 検証時 | **推奨** | 運用フラグ | 理由・補足 |
|---|---|---|---|---|---|---|
| `rhui-rhel-10-for-x86_64-baseos-eus-rhui-rpms` | rpms | 55G | 0（定義あり） | **0** | ⛔🔁 | **ダウンロードのときだけ** `--disablerepo='*' --enablerepo=...` で使う（`rhel10-download.sh`） |
| `rhui-rhel-10-for-x86_64-appstream-eus-rhui-rpms` | rpms | 67G | 0（定義あり） | **0** | ⛔🔁 | 同上 |
| `rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-rpms` | rpms | 91G | 定義なし | 必要なら **0** で定義 | ⛔🔁⚙️ | クライアントが使うときだけ定義を足す |
| `rhui-rhel-10-for-x86_64-supplementary-eus-rhui-rpms` | rpms | 75G | 定義なし | 必要なら **0** で定義 | ⛔🔁⚙️ | 同上 |
| debug／source（6 repo） | debug／source | 約 960G | 定義なし | 定義しない | — | 必要になったら `enabled=0` で定義を足す |

- ⛔ **RHEL 10 の repo を `enabled=1` にしてはいけない（推測。未検証）**。Yum サーバ（RHEL 8）自身の `dnf update` に RHEL 10（el10）のパッケージが更新候補として混ざり、OS を壊すおそれがある。
- このファイルは RHUI クライアントパッケージの管理外（手で作ったファイル）なので、パッケージの更新で上書きされることはない。
- 将来 RHEL 9 を足すときも同じ形（`rh9-rh-cloud.repo`、`/etc/pki/rhui-rhel9/`、`enabled=0`）にする。

#### Google のリポジトリ：`/etc/yum.repos.d/google-cloud.repo`（Yum サーバ）

| repo ID | 中身 | 検証時 | **推奨** | 運用フラグ | 理由・補足 |
|---|---|---|---|---|---|
| `google-compute-engine` | ゲスト環境（guest-agent、oslogin など）と **`google-rhui-client-*`** | 1 | **1** | ⚙️ | Yum サーバ自身のゲスト環境の更新に使う。クライアントにゲスト環境を配るなら、ここから取る（RHEL 10 用は `--repofrompath` で el10 の URL を指定して取れた） |
| `google-cloud-sdk` | gcloud CLI | 1 | **0** | ⚙️ | Yum サーバで gcloud を使わないなら無効でよい |
| `redhat.repo` | subscription-manager 用（中身は空） | — | 触らない | — | RHUI の環境では使わない |

## 5. httpd（`/etc/httpd/conf.d/repo.conf`）

| 設定 | 値 | 備考 |
|---|---|---|
| `DocumentRoot` | `/repo` | |
| `<Directory "/repo">` | `Options Indexes FollowSymLinks`、`AllowOverride None`、**`Require ip 10.30.0.0/16 127.0.0.1`** | 依頼書の `Require all granted` より絞った |
| `welcome.conf` | `welcome.conf.disabled` に改名 | `/` が 403 のページになるのを防ぐ |
| SELinux | `semanage fcontext -a -t httpd_sys_content_t '/repo(/.*)?'` → `restorecon -R /repo` | パッケージを追加したら `restorecon` |
| firewalld | GCE の RHEL イメージでは無効（有効なら http と 3128/tcp を開ける） | |
| 公開 URL | `http://10.30.0.10/RHEL8/baseos/` など | |

## 6. Squid（`/etc/squid/squid.conf`、Microsoft Update 向けプロキシの動作確認用）

| 設定 | 値 |
|---|---|
| 待ち受け | `http_port 3128` |
| 送信元 | `acl localnet src 10.30.1.0/24` |
| 許可する宛先 | `.windowsupdate.com` `.update.microsoft.com` `.download.microsoft.com` `.delivery.mp.microsoft.com` `.dsp.mp.microsoft.com` `go.microsoft.com` `.ntservicepack.microsoft.com` `.wustat.windows.com` `.msftconnecttest.com` |
| 注意 | `.microsoft.com` 全体は許可しない。親子関係のドメインを並べると squid 4 が起動しない |
| 確認結果 | 許可ドメインは 200/302、それ以外（example.com、rhui.googlecloud.com、www.microsoft.com）は 403 |

## 7. クライアントの設定

| 項目 | RHEL 8 | RHEL 10.2 |
|---|---|---|
| 標準の repo | `rh-cloud.repo`、`google-cloud.repo` を `enabled=0`（ファイルは残す） | 同左 |
| ローカル repo のファイル | `/etc/yum.repos.d/local-rhel8.repo`（**専用ファイル**） | `/etc/yum.repos.d/local-rhel10.repo` |
| repo の分け方 | `[local-rhel8-baseos]` と `[local-rhel8-appstream]` に**分ける** | `[local-rhel10-baseos]` と `[local-rhel10-appstream]` |
| baseurl | `http://10.30.0.10/RHEL8/baseos/`、`http://10.30.0.10/RHEL8/appstream/` | `http://10.30.0.10/RHEL10/baseos/`、`.../RHEL10/appstream/` |
| gpgcheck / gpgkey | 1 / `file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release`（OS に元からある鍵） | 同左 |
| `releasever` | なし（8） | `/etc/dnf/vars/releasever` = `10.2`（イメージの既定。ローカル repo では URL に使わないので影響なし） |
| RHUI クライアントの自動更新 | なし | `/etc/cron.daily/google-rhui-client-package-update`（閉域ではローカル repo に置かない限り何もしない） |
| 確認結果 | `dnf update` で 20 件（kernel、glibc、systemd など）を適用 | 16 件（kernel、rpm など）を適用 |

### 7.1 repo ごとの有効／無効（クライアント RHEL 8）

| ファイル | repo ID | 検証時 | **推奨** | 理由・補足 |
|---|---|---|---|---|
| `rh-cloud.repo` | 27 repo すべて（§4.1 の RHEL 8 の一覧と同じ） | 0 | **0** | 閉域では RHUI に届かない。有効のままだと `skip_if_unavailable=False` で dnf 全体が失敗する |
| `google-cloud.repo` | `google-compute-engine` | 0 | **0** | packages.cloud.google.com に届かない。ゲスト環境を更新するなら、Yum サーバで取ってローカル repo で配る |
| `google-cloud.repo` | `google-cloud-sdk` | 0 | **0** | 同上 |
| `redhat.repo` | なし（空） | — | 触らない | |
| `local-rhel8.repo` | `local-rhel8-baseos` | 1 | **1** | |
| `local-rhel8.repo` | `local-rhel8-appstream` | 1 | **1** | modules.yaml が入っていること |
| `local-rhel8.repo`（任意） | `local-rhel8-codeready-builder`／`-highavailability`／`-supplementary` | 定義なし | 必要なら **1** | Yum サーバでそれらを取ったときだけ、repo ごとに定義を足す |

### 7.2 repo ごとの有効／無効（クライアント RHEL 10.2）

| ファイル | repo ID | 検証時 | **推奨** | 理由・補足 |
|---|---|---|---|---|
| `rh-cloud.repo` | 12 repo すべて（`rhui-rhel-10-for-x86_64-{baseos,appstream,supplementary}-eus-rhui-{rpms,debug-rpms,source-rpms}`、`rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-{rpms,debug-rpms,source-rpms}`） | 0 | **0** | RHEL 8 と同じ |
| `google-cloud.repo` | `google-compute-engine`、`google-cloud-sdk` | 0 | **0** | 同上 |
| `local-rhel10.repo` | `local-rhel10-baseos` | 1 | **1** | |
| `local-rhel10.repo` | `local-rhel10-appstream` | 1 | **1** | RHEL 10 にモジュールはない |
| `local-rhel10.repo`（任意） | `local-rhel10-codeready-builder`／`-supplementary` | 定義なし | 必要なら **1** | |
| （検証用に一時作成） | `local-rhel10-google` | 一時的に 1 → 削除済み | 置かない | `google-rhui-client` の更新の試験に使っただけ |

### 7.3 ローカル repo の各項目（クライアント）

| 項目 | 値 | 必須 | 補足 |
|---|---|---|---|
| `[repo ID]` | `local-rhel8-baseos` など | 必須 | 標準の repo ID と重ならない名前にする（同じ ID だと警告が出て片方が無視される） |
| `name` | `Local RHEL 8 BaseOS (10.30.0.10)` | 任意 | |
| `baseurl` | `http://10.30.0.10/RHEL8/baseos/` | 必須 | **repo ごとに分ける**（`repodata/` が repo ごとにあるため） |
| `enabled` | `1` | 必須 | |
| `gpgcheck` | `1` | 必須 | パッケージの署名を検証する |
| `gpgkey` | `file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | 必須 | OS に元からある鍵。RHEL 10 の鍵ファイルには V6 の鍵も入っているが、RHEL 10 の rpm は扱える |
| `repo_gpgcheck` | 書かない（`0`） | — | `createrepo_c` で作ったメタデータには署名がないため |
| `metadata_expire` | 書かない（既定値） | 任意 | Yum サーバでパッケージを足しても、クライアントのキャッシュが切れるまで見えないことがある。パッチを当てる前に `dnf clean expire-cache`（または `--refresh`）を実行する（推測。検証では毎回 `dnf clean all` を実行していた） |
| `sslclientcert` など | 書かない | — | ローカル repo は HTTP で認証なし（httpd の `Require ip` でアクセス元だけ絞る） |

### 標準の repo を無効にしたときの注意

| 項目 | 内容 |
|---|---|
| `rh-cloud.repo` の扱い | RHUI クライアントパッケージの `%config`（noreplace ではない） |
| 元に戻る条件 | **パッケージ側の repo ファイルの中身が変わった版に更新したとき**、手で変えたファイルは `.rpmsave` に退避され、`enabled=1` のファイルが置かれる |
| 検証での結果 | 10.4→10.5 は repo ファイルの中身が同じだったので、`enabled=0` のまま残った |
| 対策の候補 | ローカル repo に `google-rhui-client*` を置かない／`excludepkgs=google-rhui-client*`／更新後に `enabled=0` を確認する |

## 8. パッケージの取得手順（Yum サーバ、手動ダウンロード）

| 手順 | RHEL 8（[scripts/rhel8-download.sh](scripts/rhel8-download.sh)） | RHEL 10.2（[scripts/rhel10-download.sh](scripts/rhel10-download.sh)） |
|---|---|---|
| 1. 一覧を取る | クライアントで `rpm -qa --qf '%{NAME}.%{ARCH}\n' \| sort -u` | 同左 |
| 2. 有効にする repo | baseos と appstream を**両方**（依存が 2 つの repo にまたがるため） | 同左（`--disablerepo='*'` で RHEL 8 の repo を外す） |
| 3. ダウンロード | `dnf download`（最新版）。新しく入れるパッケージは **`--resolve --alldeps`** | 同左 |
| 4. 振り分け | `repoquery --qf '%{location}'` のファイル名で baseos／appstream に分ける | 同左 |
| 5. メタデータ | `createrepo_c --update /repo/RHEL8/<repo>` | `createrepo_c --update /repo/RHEL10/<repo>` |
| 6. モジュール | **RHUI の appstream の `modules.yaml` を `modifyrepo_c --mdtype=modules` で追加（必須）** | 不要（RHEL 10 にモジュールはない） |
| 7. SELinux | `restorecon -R /repo` | 同左 |
| 実績（クライアント 1 台分） | 415 件、約 1〜2 分、1.1GB | 424 件、約 1 分、0.7GB |

### 手順の注意点（検証で見つけたもの）

| 事象 | 原因 | 対策 |
|---|---|---|
| `dnf download --resolve` が「nothing provides libxslt…」で失敗 | repo ごとに実行すると、別の repo にある依存を解決できない | baseos と appstream を両方有効にして実行する |
| クライアントで nginx（試験用）の perl 依存が足りない | `--resolve` は Yum サーバに入っている依存をダウンロードしない | `--alldeps` を付ける |
| modules.yaml がないと、新しいクライアントが既定ストリーム（1.14）ではなく最新（1.24）を選ぶ | モジュールのパッケージが普通のパッケージとして扱われる | modules.yaml を必ず入れる |

### お客様環境（RHEL 8.8）との違い（推測を含む）

| 項目 | 内容 |
|---|---|
| `$releasever` | 8.8 のクライアントでも、標準の repo 定義では `8` になり、**中身は最新の 8.10 系**。ローカル repo に 8.10 のパッケージを置けば、`dnf update` で 8.10 相当に上がる（確認済みの仕様からの推測） |
| 8.8 に固定したい場合 | RHEL 8 の証明書で `dist/rhel8/rhui/8.8/...` は 200 で取れた。ただし 8.8 以降の修正が入っているか（EUS ではないので入らないはず）は未確認 |

## 9. 証明書と GPG 鍵の役割

| | TLS クライアント証明書（＋秘密鍵） | GPG 公開鍵 |
|---|---|---|
| 何を確かめるか | RHUI から**ダウンロードしてよいか**（アクセス制御） | ダウンロードした rpm が **Red Hat の本物か**（改ざん検知） |
| いつ使うか | HTTPS 接続のとき | インストールのとき（`gpgcheck=1`） |
| ないと | 403（実体の URL。mirrorlist は証明書なしでも 200） | 署名の検証に失敗し、インストールできない |
| 秘密か | 秘密鍵 `key.pem` は秘密 | 公開鍵なので秘密ではない |
| 必要な場所 | **Yum サーバだけ**（RHUI から取る側） | **Yum サーバとクライアントの両方**（クライアントは OS に元からある鍵で足りる） |
| バージョンをまたげるか | **またげない**。RHEL 8 の証明書では RHEL 9／10、RHEL 8 の EUS／E4S も 403 | RHEL 10.2 のパッケージは release key 2（RSA）で署名されており、RHEL 8 の rpm でも検証できる |
| 更新 | RHUI クライアントパッケージの更新で入れ替わる（10.4→10.5 でシリアルが変わった。古い証明書も当面は使える） | release key 4（V6）は RHEL 8 の rpm／gpg では扱えない |

## 10. 運用上の判断ポイント

| 論点 | 結論 | 確度 |
|---|---|---|
| RHEL 8 の Yum サーバで RHEL 10 を取る（仮説 A） | GPG 鍵だけでは不可。**RHEL 10 の証明書と秘密鍵をコピーすれば技術的には可能** | 確認済み |
| 上記の規約上の扱い | PAYG の前提（ライセンスを払っているインスタンスで使う）から外れる可能性が高い。Google Cloud／Red Hat に確認が必要 | 推測 |
| 規約上きれいな代わりの案 | RHEL 10.2（将来は 9 も）の取得専用 VM を svc サブネットに置き、必要なときだけ起動して取得し、Yum サーバに転送する | 推測（未構築） |
| RHUI への経路 | Cloud NAT などでインターネットに出る必要がある。限定公開の Google アクセスの対象ドメインではない | NAT は確認済み、PGA は推測 |
