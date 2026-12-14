# Yum パッチ配信：デフォルト設定と変更すべき設定

- 作成日: 2026-12-13
- 対象：**パッチ（dnf／repo）に関係するファイルだけ**。Squid（WSUS 用）、ネットワーク、OS のほかの設定は含めない
- 前提：Google Cloud の PAYG イメージをそのまま使って構築した直後の状態を「デフォルト」とする
- 値の根拠：検証環境での実機確認（[RESULTS.md](RESULTS.md)）。各ファイルの詳しい説明は [yum-patch-settings.md](yum-patch-settings.md)

| サーバ | イメージ | 役割 |
|---|---|---|
| Yum サーバ | `rhel-cloud/rhel-8`（RHEL 8.10） | RHUI からパッケージを取得し、httpd で公開する |
| クライアント RHEL 8 | `rhel-cloud/rhel-8`（RHEL 8.10） | 閉域。Yum サーバだけを参照する |
| クライアント RHEL 10.2 | `rhel-cloud/rhel-10-2-eus`（RHEL 10.2 EUS） | 閉域。Yum サーバだけを参照する |

## 1. 変更の全体像

凡例：**変更**＝デフォルトの値を書き換える、**新規**＝ファイルを新しく作る、**そのまま**＝変更しない

| ファイル | Yum サーバ | クライアント RHEL 8 | クライアント RHEL 10.2 |
|---|---|---|---|
| `/etc/yum.repos.d/rh-cloud.repo`（RHUI） | **変更**（2 repo だけ有効） | **変更**（すべて無効） | **変更**（すべて無効） |
| `/etc/yum.repos.d/google-cloud.repo` | **変更**（sdk だけ無効） | **変更**（すべて無効） | **変更**（すべて無効） |
| `/etc/yum.repos.d/redhat.repo` | そのまま | そのまま | そのまま |
| `/etc/yum.repos.d/rh10-rh-cloud.repo` | **新規**（RHEL 10 の取得用。`enabled=0`） | — | — |
| `/etc/pki/rhui-rhel10/`（証明書・秘密鍵・CA） | **新規**（RHEL 10.2 からコピー） | — | — |
| `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10` | **新規**（RHEL 10.2 からコピー） | — | — |
| `/etc/yum.repos.d/local-rhel8.repo` | — | **新規** | — |
| `/etc/yum.repos.d/local-rhel10.repo` | — | — | **新規** |
| `/etc/pki/rhui/`（RHUI 証明書） | そのまま | そのまま | そのまま |
| `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | そのまま | そのまま | そのまま |
| `/etc/dnf/dnf.conf` | そのまま | そのまま（任意で 1 行追加） | そのまま（任意で 1 行追加） |
| `/etc/dnf/vars/releasever` | なし（そのまま） | なし（そのまま） | `10.2`（そのまま） |
| `/etc/cron.daily/google-rhui-client-package-update` | なし | なし | そのまま |
| `/etc/httpd/conf.d/repo.conf` | **新規**（リポジトリの公開） | — | — |
| `/repo/`（ローカルリポジトリ） | **新規** | — | — |

## 2. Yum サーバ（RHEL 8）

### 2.1 `/etc/yum.repos.d/rh-cloud.repo`（変更）

デフォルトでは 27 repo がすべて `enabled=1`（x86_64 と aarch64 の baseos、appstream、codeready-builder、supplementary、それに x86_64 の highavailability。それぞれ rpms／debug／source）。

| repo ID | デフォルト | **変更後** | 理由 |
|---|---|---|---|
| `rhui-rhel-8-for-x86_64-baseos-rhui-rpms` | 1 | **1** | Yum サーバ自身の更新と、クライアント用の取得元 |
| `rhui-rhel-8-for-x86_64-appstream-rhui-rpms` | 1 | **1** | 同上。modules.yaml の取得元 |
| `rhui-codeready-builder-for-rhel-8-x86_64-rhui-rpms` | 1 | **0** | 必要なときだけ `--enablerepo` で使う |
| `rhui-rhel-8-for-x86_64-highavailability-rhui-rpms` | 1 | **0** | 同上 |
| `rhui-rhel-8-for-x86_64-supplementary-rhui-rpms` | 1 | **0** | 同上 |
| x86_64 の debug／source（10 repo） | 1 | **0** | 必要なときだけ `--enablerepo` で使う（全部で約 1.7TB） |
| aarch64 の全 repo（12 repo） | 1 | **0** | x86_64 の環境では使わない |

上の表にない項目（`mirrorlist`、`gpgcheck=1`、`gpgkey`、`sslverify=1`、`sslcacert`、`sslclientcert`、`sslclientkey`）は**デフォルトのまま**。

変更のコマンド：

```bash
sudo dnf config-manager --set-disabled 'rhui-*'
sudo dnf config-manager --set-enabled rhui-rhel-8-for-x86_64-baseos-rhui-rpms rhui-rhel-8-for-x86_64-appstream-rhui-rpms
```

> ⚠️ このファイルは RHUI クライアントパッケージ（`google-rhui-client-rhel8`）の `%config` ファイル。パッケージ側のファイルの中身が変わった版に更新すると、変更は `.rpmsave` に退避され、デフォルト（すべて `enabled=1`）に戻る。更新後に `dnf repolist` で確認する。

### 2.2 `/etc/yum.repos.d/google-cloud.repo`（変更）

| repo ID | 項目 | デフォルト | **変更後** | 理由 |
|---|---|---|---|---|
| `google-compute-engine` | enabled | 1 | **1**（そのまま） | ゲスト環境と `google-rhui-client-*` の取得元 |
| `google-cloud-sdk` | enabled | 1 | **0** | Yum サーバで gcloud を使わないなら不要 |

そのほかの項目（`baseurl`、`gpgcheck=1`、`repo_gpgcheck=0`、`gpgkey=https://packages.cloud.google.com/...`）はデフォルトのまま。

### 2.3 `/etc/yum.repos.d/rh10-rh-cloud.repo`（新規）

RHEL 10.2 EUS のパッケージを取るための定義。**常に `enabled=0`** で、取得のときだけ `--disablerepo='*' --enablerepo=<ID>` で使う（[scripts/yum-server-rhel10-repo.sh](scripts/yum-server-rhel10-repo.sh) で作成）。

| 項目 | 値 | RHEL 10.2 のデフォルト（`rh-cloud.repo`）との違い |
|---|---|---|
| repo ID | `rhui-rhel-10-for-x86_64-baseos-eus-rhui-rpms`、`rhui-rhel-10-for-x86_64-appstream-eus-rhui-rpms` | 同じ ID |
| mirrorlist | `https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/10.2/x86_64/{baseos,appstream}/os` | `$releasever` → **`10.2` を直接書く**（RHEL 8 上では `$releasever` が `8` になるため） |
| enabled | **0** | 1 → **0** |
| gpgcheck | 1 | 同じ |
| gpgkey | `file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10` | ファイル名を変えた |
| sslverify | 1 | 同じ |
| sslcacert | `/etc/pki/rhui-rhel10/ca.crt` | `/etc/pki/rhui/` → **`/etc/pki/rhui-rhel10/`** |
| sslclientcert | `/etc/pki/rhui-rhel10/content.crt` | `/etc/pki/rhui/product/content.crt` から変更 |
| sslclientkey | `/etc/pki/rhui-rhel10/key.pem` | `/etc/pki/rhui/key.pem` から変更 |

> ⛔ `enabled=1` にしてはいけない。Yum サーバ自身の `dnf update` に RHEL 10 のパッケージが混ざるおそれがある（推測）。
>
> ⚠️ RHEL 10 の証明書を RHEL 8 のインスタンスで使うのは、規約上許されない可能性がある（[RESULTS.md](RESULTS.md) の T4）。採用する前に Google Cloud／Red Hat に確認する。

### 2.4 `/etc/pki/rhui-rhel10/` と RHEL 10 の GPG 鍵（新規）

| コピー先（Yum サーバ） | コピー元（RHEL 10.2） | 権限 |
|---|---|---|
| `/etc/pki/rhui-rhel10/ca.crt` | `/etc/pki/rhui/ca.crt` | 600 root |
| `/etc/pki/rhui-rhel10/content.crt` | `/etc/pki/rhui/product/content.crt` | 600 root |
| `/etc/pki/rhui-rhel10/key.pem` | `/etc/pki/rhui/key.pem`（**秘密鍵**） | 600 root |
| `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10` | `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | 644 root |

- RHEL 10.2 の RHUI クライアントパッケージを更新すると、証明書と秘密鍵が入れ替わる（10.4→10.5 で確認済み）。その場合はコピーし直す。
- RHEL 8 の `/etc/pki/rhui/` とファイル名が同じなので、同じ場所には置かない。

### 2.5 `/etc/httpd/conf.d/repo.conf`（新規）と `/repo`

| 項目 | デフォルト | **変更後** |
|---|---|---|
| DocumentRoot | `/var/www/html`（`httpd.conf`） | **`/repo`**（`repo.conf` で上書き） |
| `<Directory "/repo">` | なし | `Options Indexes FollowSymLinks`、`AllowOverride None`、`Require ip 10.30.0.0/16 127.0.0.1` |
| `welcome.conf` | 有効 | **`welcome.conf.disabled` に改名** |
| SELinux（`/repo`） | なし | `httpd_sys_content_t`（`semanage fcontext` ＋ `restorecon -R /repo`） |
| `/repo` の構成 | なし | `/repo/RHEL8/{baseos,appstream}/`、`/repo/RHEL10/{baseos,appstream}/`、`/repo/RHEL9/`、`/repo/keys/` |

### 2.6 変更しないもの（Yum サーバ）

| ファイル | デフォルト | 理由 |
|---|---|---|
| `/etc/dnf/dnf.conf` | `gpgcheck=1`、`installonly_limit=3`、`clean_requirements_on_remove=True`、`best=True`、`skip_if_unavailable=False` | 変更は不要。`skip_if_unavailable=False` なので、使わない repo を無効にしておくことが大事（2.1） |
| `/etc/pki/rhui/*` | RHEL 8 の RHUI 証明書 | RHUI クライアントパッケージが管理する |
| `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | RHEL 8 の GPG 鍵 | RHEL 10.2 のパッケージも同じ release key 2 で署名されている |
| `/etc/yum.repos.d/redhat.repo` | 空（subscription-manager 用） | RHUI では使わない |

## 3. クライアント RHEL 8

### 3.1 `/etc/yum.repos.d/rh-cloud.repo`（変更）

| repo ID | デフォルト | **変更後** | 理由 |
|---|---|---|---|
| 27 repo すべて | 1 | **0** | 閉域では RHUI に届かない。有効のままだと `skip_if_unavailable=False` のため dnf 全体が失敗する |

```bash
sudo sed -i 's/^enabled=1/enabled=0/' /etc/yum.repos.d/rh-cloud.repo
```

- ファイルは**消さない**。RHUI クライアントパッケージが管理しているファイルなので、消してもパッケージの更新でまた作られる。
- ⚠️ Yum サーバと同じく、RHUI クライアントパッケージの更新で元に戻ることがある（3.4 の任意設定で防げる）。

### 3.2 `/etc/yum.repos.d/google-cloud.repo`（変更）

| repo ID | デフォルト | **変更後** | 理由 |
|---|---|---|---|
| `google-compute-engine` | 1 | **0** | packages.cloud.google.com に届かない |
| `google-cloud-sdk` | 1 | **0** | 同上 |

### 3.3 `/etc/yum.repos.d/local-rhel8.repo`（新規）

```ini
[local-rhel8-baseos]
name=Local RHEL 8 BaseOS (10.30.0.10)
baseurl=http://10.30.0.10/RHEL8/baseos/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release

[local-rhel8-appstream]
name=Local RHEL 8 AppStream (10.30.0.10)
baseurl=http://10.30.0.10/RHEL8/appstream/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
```

| 項目 | 値 | ポイント |
|---|---|---|
| ファイル | 専用ファイル | 標準の repo ファイルに追記しない（更新で置き換わるため） |
| repo の分け方 | baseos と appstream で分ける | `repodata/` が repo ごとにあるため |
| gpgkey | OS に元からある鍵 | 鍵の配布は不要 |
| appstream | Yum サーバ側で modules.yaml を入れておくこと | ないと、モジュールのストリームの選択がおかしくなる |

### 3.4 `/etc/dnf/dnf.conf`（任意で 1 行追加）

| 項目 | デフォルト | **変更後（任意）** | 理由 |
|---|---|---|---|
| `excludepkgs` | なし | `excludepkgs=google-rhui-client*` | RHUI クライアントパッケージの更新で `rh-cloud.repo` が元に戻るのを防ぐ（未検証。rpm の仕組みからの推測） |
| ほかの項目 | `gpgcheck=1`、`installonly_limit=3`、`best=True`、`skip_if_unavailable=False` など | そのまま | |

Yum サーバのローカル repo に `google-rhui-client*` を置かない運用なら、この行はなくてもよい。

## 4. クライアント RHEL 10.2

### 4.1 `/etc/yum.repos.d/rh-cloud.repo`（変更）

| repo ID | デフォルト | **変更後** |
|---|---|---|
| 12 repo すべて（`rhui-rhel-10-for-x86_64-{baseos,appstream,supplementary}-eus-rhui-{rpms,debug-rpms,source-rpms}`、`rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-{rpms,debug-rpms,source-rpms}`） | 1 | **0** |

コマンドと注意は RHEL 8 と同じ（3.1）。

### 4.2 `/etc/yum.repos.d/google-cloud.repo`（変更）

| repo ID | デフォルト | **変更後** |
|---|---|---|
| `google-compute-engine` | 1 | **0** |
| `google-cloud-sdk` | 1 | **0** |

RHEL 10 のデフォルトでは、gpgkey がローカルのファイル（`/etc/pki/rpm-gpg/RPM-GPG-KEY-google-v10.gpg`）になっている。RHEL 8 では URL。無効にするだけなので影響はない。

### 4.3 `/etc/yum.repos.d/local-rhel10.repo`（新規）

```ini
[local-rhel10-baseos]
name=Local RHEL 10.2 BaseOS (10.30.0.10)
baseurl=http://10.30.0.10/RHEL10/baseos/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release

[local-rhel10-appstream]
name=Local RHEL 10.2 AppStream (10.30.0.10)
baseurl=http://10.30.0.10/RHEL10/appstream/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
```

### 4.4 変更しないもの（RHEL 10.2）

| ファイル | デフォルト | 理由 |
|---|---|---|
| `/etc/dnf/vars/releasever` | `10.2` | EUS で 10.2 に固定するための値。ローカル repo の URL には使っていないので影響はないが、残しておく |
| `/etc/cron.daily/google-rhui-client-package-update` | 毎日 `yum -y -q update 'google-rhui-client*'` | 閉域ではローカル repo に該当パッケージがなければ何もしない。3.4 の `excludepkgs` を入れた場合も何もしない |
| `/etc/dnf/dnf.conf` | RHEL 8 と同じ | 3.4 と同じく、任意で `excludepkgs=google-rhui-client*` を追加 |
| `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | release key 2、auxiliary key 3、release key 4（V6） | RHEL 10 の rpm はすべて扱える |

## 5. 変更後の確認

| サーバ | コマンド | 期待する結果 |
|---|---|---|
| Yum サーバ | `dnf repolist` | `google-compute-engine`、`rhui-rhel-8-for-x86_64-baseos-rhui-rpms`、`rhui-rhel-8-for-x86_64-appstream-rhui-rpms` の 3 つだけ |
| Yum サーバ | `grep -c '^enabled=1' /etc/yum.repos.d/rh10-rh-cloud.repo` | `0` |
| Yum サーバ | `curl -s -o /dev/null -w '%{http_code}\n' http://10.30.0.10/RHEL8/baseos/repodata/repomd.xml` | `200` |
| クライアント | `dnf repolist` | `local-rhel8-*`（または `local-rhel10-*`）の 2 つだけ |
| クライアント | `dnf clean expire-cache && dnf check-update` | エラーにならない（更新があれば一覧が出る） |
| クライアント（RHEL 8） | `dnf module list nginx` など | ストリームの一覧が出る（modules.yaml が効いている） |
| 全サーバ（RHUI クライアント更新後） | `ls /etc/yum.repos.d/*.rpmsave; dnf repolist` | `.rpmsave` があれば、repo ファイルがデフォルトに戻っているので設定し直す |
