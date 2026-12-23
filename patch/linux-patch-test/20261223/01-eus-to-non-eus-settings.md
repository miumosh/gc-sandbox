# EUS から非 EUS にするための設定変更

## 結論

変えるのは主に Yum サーバです。クライアントの `releasever` を消すだけでは、非 EUS にはなりません。

| 対象 | 変えるもの | 変更前（EUS） | 変更後（非 EUS） |
|---|---|---|---|
| Yum サーバ | 証明書・秘密鍵・CA | EUS 版の VM のもの | **標準版（`rhel-cloud/rhel-10`）の VM のもの** |
| Yum サーバ | repo 定義の URL | `content/eus/rhel10/rhui/10.2/…` | **`content/dist/rhel10/rhui/10/…`** |
| Yum サーバ | repo ID | `…-baseos-eus-rhui-rpms` | `…-baseos-rhui-rpms` |
| Yum サーバ | ダウンロード方法 | クライアントにあるパッケージ名の最新版だけ | **依存もすべて取る**（`--resolve --alldeps`） |
| Yum サーバ | 置き場所 | `/repo/RHEL10` | `/repo/RHEL10-std`（EUS と混ぜない） |
| クライアント | `baseurl` | `http://<Yum サーバ>/RHEL10/…` | `http://<Yum サーバ>/RHEL10-std/…` |
| クライアント | `/etc/dnf/vars/releasever` | `10.2` | 閉域では影響しない。誤解を避けるため消すことを勧める |
| 変更なし | GPG 鍵 | `RPM-GPG-KEY-redhat-release` | 同じファイル（sha256 が一致。確認済み） |

> 本番の前に、証明書を別の VM で使うことの可否を Google Cloud サポートに確認してください。確認が済むまでの代わりの案は「証明書をコピーしない構成」にあります。

## 変更前後の repo 定義（Yum サーバ）

変更前：`/etc/yum.repos.d/rh10-rh-cloud.repo`（EUS）

```ini
[rhui-rhel-10-for-x86_64-baseos-eus-rhui-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - baseos - EUS 10.2 from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/10.2/x86_64/baseos/os
enabled=0
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10
sslverify=1
sslcacert=/etc/pki/rhui-rhel10/ca.crt
sslclientcert=/etc/pki/rhui-rhel10/content.crt
sslclientkey=/etc/pki/rhui-rhel10/key.pem
```

変更後：`/etc/yum.repos.d/rh10std-rh-cloud.repo`（標準）

```ini
[rhui-rhel-10-for-x86_64-baseos-rhui-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - baseos from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel10/rhui/10/x86_64/baseos/os
enabled=0
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10
sslverify=1
sslcacert=/etc/pki/rhui-rhel10-std/ca.crt
sslclientcert=/etc/pki/rhui-rhel10-std/content.crt
sslclientkey=/etc/pki/rhui-rhel10-std/key.pem

[rhui-rhel-10-for-x86_64-appstream-rhui-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - appstream from RHUI (RPMs)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/dist/rhel10/rhui/10/x86_64/appstream/os
enabled=0
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10
sslverify=1
sslcacert=/etc/pki/rhui-rhel10-std/ca.crt
sslclientcert=/etc/pki/rhui-rhel10-std/content.crt
sslclientkey=/etc/pki/rhui-rhel10-std/key.pem
```

- **URL に `10` を直接書く**：Yum サーバは RHEL 8 なので、`$releasever` を使うと `8` になります。
- **`enabled=0`**：Yum サーバ自身の `dnf update` に RHEL 10 のパッケージが混ざるのを防ぎます。ダウンロードのときだけ有効にします。
- **証明書は 3 点セットで入れ替える**：EUS の証明書で標準の repo を取ろうとすると 403、その逆も 403 です（確認済み）。

## 手順 1：証明書を用意する（Yum サーバ）

標準版の RHEL 10 の PAYG の VM から、次の 3 つを取り出して Yum サーバに置きます。

| 標準版の VM | Yum サーバ |
|---|---|
| `/etc/pki/rhui/ca.crt` | `/etc/pki/rhui-rhel10-std/ca.crt` |
| `/etc/pki/rhui/product/content.crt` | `/etc/pki/rhui-rhel10-std/content.crt` |
| `/etc/pki/rhui/key.pem` | `/etc/pki/rhui-rhel10-std/key.pem` |

```bash
sudo install -d -m 700 /etc/pki/rhui-rhel10-std
sudo install -m 600 -o root -g root ca.crt content.crt key.pem /etc/pki/rhui-rhel10-std/
sudo restorecon -R /etc/pki/rhui-rhel10-std
```

- `key.pem` は秘密鍵です。コピーの途中で使ったファイルは、作業端末などに残さないでください。
- ファイル名は EUS 版と同じです。EUS 用の `/etc/pki/rhui-rhel10/` に上書きしないでください。

## 手順 2：RHUI に届くか確かめる（Yum サーバ）

```bash
P=/etc/pki/rhui-rhel10-std
sudo curl -s -o /dev/null -w '%{http_code}\n' \
  --cacert $P/ca.crt --cert $P/content.crt --key $P/key.pem \
  https://rhui.googlecloud.com/pulp/content/content/dist/rhel10/rhui/10/x86_64/baseos/os/repodata/repomd.xml
# 200 なら成功。403 なら証明書と URL の組み合わせが違う

sudo dnf -q --disablerepo='*' --enablerepo=rhui-rhel-10-for-x86_64-baseos-rhui-rpms --refresh \
  repoquery --latest-limit 1 --qf '%{version}' redhat-release
# 2026-12-23 時点では 10.3
```

## 手順 3：依存も含めてダウンロードする（Yum サーバ）

クライアントのパッケージ名のうち RHUI にあるものを、`追加のパッケージ` としても渡します。こうすると `--resolve --alldeps` で依存もすべて取れます。

```bash
# クライアントで一覧を作り、Yum サーバの /tmp/rhel102-client.list に置く
rpm -qa --qf '%{NAME}.%{ARCH}\n' | sort -u

# Yum サーバ
B=rhui-rhel-10-for-x86_64-baseos-rhui-rpms
A=rhui-rhel-10-for-x86_64-appstream-rhui-rpms
sudo dnf -q --disablerepo='*' --enablerepo=$B --enablerepo=$A \
  repoquery --latest-limit 1 --qf '%{name}.%{arch}' | sort -u > /tmp/rhel10-avail.list
sort -u /tmp/rhel102-client.list | comm -12 /tmp/rhel10-avail.list - > /tmp/rhel10-get.list

sudo RHEL10_SRC=std RHEL10_BASE=/repo/RHEL10-std \
  bash rhel10-download.sh /tmp/rhel102-client.list $(cat /tmp/rhel10-get.list)
```

- RHUI にない名前（`gce-disk-expand` など、Google のパッケージ）を渡すと、`No package available` で止まります。上の `comm` で除いています。
- 検証では 430 件、710MB、40 秒でした。
- スクリプトは `createrepo_c` と `restorecon` も実行します。RHEL 10 にはモジュールがないので、`modules.yaml` の作業はいりません。

## 手順 4：クライアントの向き先を変える

`/etc/yum.repos.d/local-rhel10.repo`

```ini
[local-rhel10-baseos]
name=Local RHEL 10 BaseOS
baseurl=http://10.30.0.10/RHEL10-std/baseos/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release

[local-rhel10-appstream]
name=Local RHEL 10 AppStream
baseurl=http://10.30.0.10/RHEL10-std/appstream/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
```

`rh-cloud.repo` と `google-cloud.repo` は `enabled=0` のままにします（閉域では届かず、dnf 全体が失敗するため）。

```bash
sudo dnf clean all
sudo dnf repolist                                # local-rhel10-* の 2 つだけが出る
sudo dnf check-update redhat-release             # 10.3 が出る
sudo dnf update --setopt=tsflags=test            # インストールせずに、更新できるかだけを確かめる
```

## 手順 5：更新して確かめる（クライアント）

先に**ディスクのスナップショット**を取ります。10.3 に上げた後で 10.2 に戻すのは現実的ではありません。

```bash
sudo dnf update
sudo reboot
cat /etc/redhat-release      # Red Hat Enterprise Linux release 10.3
uname -r                     # el10_3 のカーネル
```

ds_agent など、カーネルに依存する製品は、10.3 のカーネルに対応しているかを先に確かめます。

## 切り替え後の片付けと戻し方

| 場面 | 作業 |
|---|---|
| EUS が不要になった | Yum サーバの `rh10-rh-cloud.repo`、`/etc/pki/rhui-rhel10/`、`/repo/RHEL10` を外す。EUS を払っていない VM に EUS のパッケージを配らないため |
| 更新の前に戻したい | クライアントの `baseurl` を `/RHEL10/` に戻し、`dnf clean all` を実行する |
| 更新の後に戻したい | スナップショットから戻す |
| 新しく VM を作る | 標準のイメージ（`rhel-cloud/rhel-10`）を使う |
| 今ある EUS 版の VM | repo を変えても **EUS の料金はかかり続ける**（ライセンスがディスクに付いているため）。止めたいなら標準のイメージで作り直す |

## 証明書をコピーしない構成（規約の確認が済むまでの案）

標準版の RHEL 10 の VM を取得用に 1 台置きます（普段は停止）。その VM で `dnf download` し、RPM を Yum サーバに転送します。各 VM が自分の証明書だけを使うので、「証明書を別の VM で使ってよいか」という論点がなくなります。

費用は、起動中が約 22 円/時、停止中はディスク代だけです（20GB で約 414 円/月）。

## 参考：VM が RHUI に直接つながっている場合

閉域でない VM では、クライアント自身の RHUI クライアントのパッケージを入れ替えます。**未検証**です。

```bash
sudo rm -f /etc/dnf/vars/releasever
sudo dnf --disablerepo='*' remove google-rhui-client-rhel10-eus
sudo dnf install google-rhui-client-rhel10
sudo dnf update
```

`releasever` を消すだけでは、repo 定義と証明書が EUS のままなので、非 EUS にはなりません。
