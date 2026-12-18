# RHEL 8／RHEL 10 の /etc/yum.repos.d/ の既定の内容

GCE の公開イメージから作った VM で、`/etc/yum.repos.d/` に最初から入っている repo ファイルの内容をまとめる。

- 作成日: 2026-12-18
- 対象: ptc-cli-rhel8（`rhel-cloud/rhel-8`、RHEL 8.10）、ptc-cli-rhel102（`rhel-cloud/rhel-10-2-eus`、RHEL 10.2）。ptc-yum（RHEL 8.10）は ptc-cli-rhel8 と同じ内容（3 ファイルとも一致を確認）
- イメージは 2026-12 時点のもの。イメージやパッケージが新しくなると内容も変わりうる

## 1. 取得方法と確からしさ

検証で既に `enabled=1` → `0` に書き換えているため、今の実機のファイルは既定ではない。そこで、次の方法で既定の内容を出した。

| ファイル | 既定の内容の出どころ | 確からしさ |
|---|---|---|
| `rh-cloud.repo` | 構築直後のログ（[scripts/logs/T0-ptc-cli-rhel8.log](scripts/logs/T0-ptc-cli-rhel8.log)、[T0-ptc-cli-rhel102.log](scripts/logs/T0-ptc-cli-rhel102.log)）の `cat` 結果 | **確定**。SHA-256 が RPM データベースの値（`rpm -q --dump`）と一致した |
| `google-cloud.repo` | 同じ T0 ログ | **ほぼ確定**。パッケージの所有物ではないので RPM では照合できない。構築直後で変更前のログであり、今の実機との差分も `enabled=` の行だけ |
| `redhat.repo` | 同じ T0 ログ | **ほぼ確定**。今の実機と完全に一致（変更していない） |

今の実機との差分は、3 台とも `enabled=1` → `enabled=0` の行だけだった（`client-rhel*-local-repo.sh` の `sed` による）。それ以外の行は既定のまま。

## 2. 一覧

| OS | ファイル | 所有パッケージ | サイズ | 中身 | 既定の enabled |
|---|---|---|---|---|---|
| RHEL 8 | `rh-cloud.repo` | `google-rhui-client-rhel8-10.1-1.noarch`（`%config`、noreplace なし） | 12,192 B | RHUI の repo 27 個（x86_64 と aarch64） | **すべて 1** |
| RHEL 8 | `google-cloud.repo` | なし（イメージ作成時に置かれる） | 591 B | Google のエージェントと Cloud SDK の 2 個 | すべて 1 |
| RHEL 8 | `redhat.repo` | なし（subscription-manager が作る） | 358 B | コメントだけ（repo なし） | — |
| RHEL 10.2 | `rh-cloud.repo` | `google-rhui-client-rhel10-eus-10.5-1.x86_64`（`%config`、noreplace なし） | 5,769 B | RHUI の EUS の repo 12 個（x86_64 のみ） | **すべて 1** |
| RHEL 10.2 | `google-cloud.repo` | なし | 515 B | Google のエージェントと Cloud SDK の 2 個 | すべて 1 |
| RHEL 10.2 | `redhat.repo` | なし | 376 B | コメントだけ（repo なし） | — |

検証で追加したファイル（既定にはない）: `local-rhel8.repo`、`local-rhel10.repo`（クライアント）、`rh10-rh-cloud.repo`（Yum サーバ）。

### 2-1. 主な特徴（RHEL 8 と RHEL 10 の違い）

| 項目 | RHEL 8 | RHEL 10.2 EUS |
|---|---|---|
| RHUI の URL | `.../content/dist/rhel8/rhui/$releasever/<arch>/...` | `.../content/eus/rhel10/rhui/$releasever/x86_64/...`（EUS 用のパス） |
| `$releasever` | 既定（`8`） | `/etc/dnf/vars/releasever` に **`10.2`** が入っていて、マイナーバージョンに固定される |
| アーキテクチャ | `$basearch` を使わず、**aarch64 の repo も x86_64 の VM で enabled=1** | x86_64 だけ |
| repo の種類 | baseos、appstream、codeready-builder、supplementary、highavailability（x86_64 のみ） × rpms／debug／source | baseos、appstream、codeready-builder、supplementary × rpms／debug／source（highavailability なし） |
| debug／source の repo | **enabled=1**（RHEL の通常の既定とは違い、有効になっている） | 同じく enabled=1 |
| GCE の repo の GPG 鍵 | URL（`https://packages.cloud.google.com/yum/doc/*.gpg`） | ローカルファイル（`/etc/pki/rpm-gpg/RPM-GPG-KEY-google-v10.gpg`） |
| 所有パッケージに入っているもの | repo ファイル、`/etc/pki/rhui/` の証明書と鍵、`/usr/bin/rhui-set-release` | 左に加えて `/etc/cron.daily/google-rhui-client-package-update`（RHUI クライアントのパッケージを毎日更新） |
| RHUI の認証 | `sslcacert=/etc/pki/rhui/ca.crt`、`sslclientcert=/etc/pki/rhui/product/content.crt`、`sslclientkey=/etc/pki/rhui/key.pem`（両方同じ） | 同じ |

### 2-2. 補足（推測を含む）

- `rh-cloud.repo` は `%config`（noreplace なし）なので、RHUI クライアントのパッケージが更新されて**ファイルの中身が変わったとき**は、手で変えたファイルが `.rpmsave` に退避され、既定（すべて enabled=1）に戻る（RESULTS.md の T8 で確認済み）。閉域では RHUI に届かないので、ローカル repo にこのパッケージを置かない限り更新は起きない。
- `redhat.repo` は subscription-manager が管理するファイル。RHUI の VM はサブスクリプション登録をしないので、コメントだけの空の状態が既定（推測：登録すると中身が自動で書かれる）。
- `google-cloud.repo` はどのパッケージにも属さず、イメージの作成時に置かれたもの（推測）。日付がイメージの作成日（RHEL 8: 12/2、RHEL 10: 12/3）と同じ。

## 3. RHEL 8.10（ptc-cli-rhel8）の既定の cat 結果

### 3-1. rh-cloud.repo の section と enabled（27 個）

| section | enabled |
|---|---|
| `rhui-codeready-builder-for-rhel-8-aarch64-rhui-debug-rpms` | 1 |
| `rhui-codeready-builder-for-rhel-8-aarch64-rhui-rpms` | 1 |
| `rhui-codeready-builder-for-rhel-8-aarch64-rhui-source-rpms` | 1 |
| `rhui-codeready-builder-for-rhel-8-x86_64-rhui-debug-rpms` | 1 |
| `rhui-codeready-builder-for-rhel-8-x86_64-rhui-rpms` | 1 |
| `rhui-codeready-builder-for-rhel-8-x86_64-rhui-source-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-appstream-debug-rhui-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-appstream-rhui-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-appstream-source-rhui-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-baseos-debug-rhui-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-baseos-rhui-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-baseos-source-rhui-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-supplementary-debug-rhui-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-supplementary-rhui-rpms` | 1 |
| `rhui-rhel-8-for-aarch64-supplementary-source-rhui-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-appstream-rhui-debug-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-appstream-rhui-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-appstream-rhui-source-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-baseos-rhui-debug-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-baseos-rhui-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-baseos-rhui-source-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-highavailability-debug-rhui-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-highavailability-rhui-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-highavailability-source-rhui-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-supplementary-rhui-debug-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-supplementary-rhui-rpms` | 1 |
| `rhui-rhel-8-for-x86_64-supplementary-rhui-source-rpms` | 1 |

### 3-2. /etc/yum.repos.d/google-cloud.repo

```ini
$ cat /etc/yum.repos.d/google-cloud.repo
[google-compute-engine]
name=Google Compute Engine
baseurl=https://packages.cloud.google.com/yum/repos/google-compute-engine-el8-x86_64-stable
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://packages.cloud.google.com/yum/doc/yum-key.gpg
       https://packages.cloud.google.com/yum/doc/rpm-package-key.gpg
[google-cloud-sdk]
name=Google Cloud SDK
baseurl=https://packages.cloud.google.com/yum/repos/cloud-sdk-el8-x86_64
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://packages.cloud.google.com/yum/doc/yum-key.gpg
       https://packages.cloud.google.com/yum/doc/rpm-package-key.gpg
```

### 3-3. /etc/yum.repos.d/redhat.repo

```ini
$ cat /etc/yum.repos.d/redhat.repo
#
# Certificate-Based Repositories
# Managed by (rhsm) subscription-manager
#
# *** This file is auto-generated.  Changes made here will be over-written. ***
# *** Use "subscription-manager repo-override --help" if you wish to make changes. ***
#
# If this file is empty and this system is subscribed consider
# a "yum repolist" to refresh available repos
#
```

### 3-4. /etc/yum.repos.d/rh-cloud.repo

<details><summary>全文（長いので折りたたみ）</summary>

```ini
$ cat /etc/yum.repos.d/rh-cloud.repo
[rhui-codeready-builder-for-rhel-8-aarch64-rhui-debug-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 8 ARM 64 (Debug RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/codeready-builder/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-codeready-builder-for-rhel-8-aarch64-rhui-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 8 ARM 64 (RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/codeready-builder/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-codeready-builder-for-rhel-8-aarch64-rhui-source-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 8 ARM 64 (Source RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/codeready-builder/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-codeready-builder-for-rhel-8-x86_64-rhui-debug-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 8 x86_64 (Debug RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/codeready-builder/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-codeready-builder-for-rhel-8-x86_64-rhui-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 8 x86_64 (RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/codeready-builder/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-codeready-builder-for-rhel-8-x86_64-rhui-source-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 8 x86_64 (Source RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/codeready-builder/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-appstream-debug-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - AppStream (Debug RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/appstream/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-appstream-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - AppStream (RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/appstream/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-appstream-source-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - AppStream (Source RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/appstream/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-baseos-debug-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - BaseOS (Debug RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/baseos/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-baseos-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - BaseOS (RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/baseos/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-baseos-source-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - BaseOS (Source RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/baseos/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-supplementary-debug-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - Supplementary (Debug RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/supplementary/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-supplementary-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - Supplementary (RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/supplementary/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-aarch64-supplementary-source-rhui-rpms]
name=Red Hat Enterprise Linux 8 for ARM 64 - Supplementary (Source RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/aarch64/supplementary/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-appstream-rhui-debug-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - AppStream from RHUI (Debug RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/appstream/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-appstream-rhui-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - AppStream from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/appstream/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-appstream-rhui-source-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - AppStream from RHUI (Source RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/appstream/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-baseos-rhui-debug-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - BaseOS from RHUI (Debug RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/baseos/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-baseos-rhui-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - BaseOS from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/baseos/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-baseos-rhui-source-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - BaseOS from RHUI (Source RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/baseos/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-highavailability-debug-rhui-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - High Availability (Debug RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/highavailability/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-highavailability-rhui-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - High Availability (RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/highavailability/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-highavailability-source-rhui-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - High Availability (Source RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/highavailability/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-supplementary-rhui-debug-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - Supplementary (Debug RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/supplementary/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-supplementary-rhui-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - Supplementary (RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/supplementary/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-8-for-x86_64-supplementary-rhui-source-rpms]
name=Red Hat Enterprise Linux 8 for x86_64 - Supplementary (Source RPMs) from RHUI
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel8/rhui/$releasever/x86_64/supplementary/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem
```

</details>

## 4. RHEL 10.2 EUS（ptc-cli-rhel102）の既定の cat 結果

### 4-1. rh-cloud.repo の section と enabled（12 個）

| section | enabled |
|---|---|
| `rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-debug-rpms` | 1 |
| `rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-rpms` | 1 |
| `rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-source-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-appstream-eus-rhui-debug-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-appstream-eus-rhui-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-appstream-eus-rhui-source-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-baseos-eus-rhui-debug-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-baseos-eus-rhui-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-baseos-eus-rhui-source-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-supplementary-eus-rhui-debug-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-supplementary-eus-rhui-rpms` | 1 |
| `rhui-rhel-10-for-x86_64-supplementary-eus-rhui-source-rpms` | 1 |

### 4-2. /etc/yum.repos.d/google-cloud.repo

```ini
$ cat /etc/yum.repos.d/google-cloud.repo
[google-compute-engine]
name=Google Compute Engine
baseurl=https://packages.cloud.google.com/yum/repos/google-compute-engine-el10-x86-64-stable
enabled=1
gpgcheck=1
repo_gpgcheck=0
# POINT TO THE LOCAL BINARY FILE
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-google-v10.gpg
[google-cloud-sdk]
name=Google Cloud SDK
baseurl=https://packages.cloud.google.com/yum/repos/cloud-sdk-el10-x86_64
enabled=1
gpgcheck=1
repo_gpgcheck=0
# POINT TO THE LOCAL BINARY FILE
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-google-v10.gpg
```

### 4-3. /etc/yum.repos.d/redhat.repo

```ini
$ cat /etc/yum.repos.d/redhat.repo
#
# Certificate-Based Repositories
# Managed by (rhsm) subscription-manager
#
# *** This file is auto-generated.  Changes made here will be overwritten. ***
# *** Use "subscription-manager repo-override --help" if you wish to make changes. ***
#
# If this file is empty and this system is subscribed, consider
# running "dnf repolist" to refresh the available repositories.
#
```

### 4-4. /etc/yum.repos.d/rh-cloud.repo

<details><summary>全文（長いので折りたたみ）</summary>

```ini
$ cat /etc/yum.repos.d/rh-cloud.repo
[rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-debug-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 10 x86_64 - Extended Update Support from RHUI (Debug RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/codeready-builder/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 10 x86_64 - Extended Update Support from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/codeready-builder/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-codeready-builder-for-rhel-10-x86_64-eus-rhui-source-rpms]
name=Red Hat CodeReady Linux Builder for RHEL 10 x86_64 - Extended Update Support from RHUI (Source RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/codeready-builder/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-appstream-eus-rhui-debug-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - AppStream - Extended Update Support from RHUI (Debug RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/appstream/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-appstream-eus-rhui-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - AppStream - Extended Update Support from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/appstream/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-appstream-eus-rhui-source-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - AppStream - Extended Update Support from RHUI (Source RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/appstream/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-baseos-eus-rhui-debug-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - BaseOS - Extended Update Support from RHUI (Debug RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/baseos/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-baseos-eus-rhui-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - BaseOS - Extended Update Support from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/baseos/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-baseos-eus-rhui-source-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - BaseOS - Extended Update Support from RHUI (Source RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/baseos/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-supplementary-eus-rhui-debug-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - Supplementary - Extended Update Support from RHUI (Debug RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/supplementary/debug
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-supplementary-eus-rhui-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - Supplementary - Extended Update Support from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/supplementary/os
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem

[rhui-rhel-10-for-x86_64-supplementary-eus-rhui-source-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - Supplementary - Extended Update Support from RHUI (Source RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/$releasever/x86_64/supplementary/source/SRPMS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
sslverify=1
sslcacert=/etc/pki/rhui/ca.crt
sslclientcert=/etc/pki/rhui/product/content.crt
sslclientkey=/etc/pki/rhui/key.pem
```

</details>

