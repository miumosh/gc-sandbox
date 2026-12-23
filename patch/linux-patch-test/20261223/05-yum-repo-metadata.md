# yum-repo-metadata.md の構成でインストールできるか

対象：`../docs/yum-repo-metadata.md`（RHEL 8 のリポジトリ）

## 結論

| 構成 | 通常のパッケージ | モジュールのパッケージ |
|---|---|---|
| **現在**：`reposync` ＋ 親ディレクトリで `createrepo_c` | **入る** | **入らない**（dnf がエラーで拒否する） |
| **変更後**：`reposync --download-metadata` ＋ repo ごとの `baseurl` | **入る** | **入る**（ストリームも選べる） |

- **変更後の構成を勧めます。** 方針は正しいですが、資料の `baseurl` は直す必要があります（「資料で直すところ」）。
- 確度：**確認済み**。RHUI から `reposync` し、RHEL 8.10 のクライアントで入れました。容量を抑えるため、RPM は tree と redis だけに絞っています（メタデータは全体）。先に試した AlmaLinux 8 でも同じ結果でした。
- 「モジュール」は RHEL 8 の AppStream の仕組みです。例：`httpd:2.4`、`squid:4`、`container-tools:rhel8`（podman）、`nginx`、`redis`。

## 図：2 つの構成の違い

![現在の構成と変更後の構成](fig/repo-layout.svg)

## 資料で直すところ

| # | 資料の記述 | 直した内容 | 理由 |
|---|---|---|---|
| 1 | `baseurl=…/RHEL8/rhel-8-for-x86_64-appstream-rhui-rpms` | `baseurl=…/RHEL8/rhui-rhel-8-for-x86_64-appstream-rhui-rpms`（先頭に `rhui-` を足す） | `reposync` は **repo ID をそのままディレクトリ名にする**。資料のままだと 404 になる（確認済み。ディレクトリ名を変えている場合は、その名前に合わせる） |
| 2 | `…/Package` | `…/Packages/<頭文字>/` | 実際のディレクトリ名（確認済み）。クライアントの設定には影響しない |
| 3 | `google.cloud.repo` | `google-cloud.repo`。できれば**専用のファイル**（`local-rhel8.repo` など） | Google のパッケージの更新で書き換わるおそれがある（推測） |
| 4 | `gpgkey` なし | `gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` を足す | なくても動いたが（確認済み）、鍵が取り込まれていない VM では失敗する |

直した後のクライアントの設定：

```ini
# /etc/yum.repos.d/local-rhel8.repo
[local-rhel8-appstream]
name=Local RHEL 8 AppStream
baseurl=http://172.21.128.9/RHEL8/rhui-rhel-8-for-x86_64-appstream-rhui-rpms
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
enabled=1

[local-rhel8-baseos]
name=Local RHEL 8 BaseOS
baseurl=http://172.21.128.9/RHEL8/rhui-rhel-8-for-x86_64-baseos-rhui-rpms
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
enabled=1
```

## 試した結果

| 操作 | 現在（親で `createrepo_c`） | 変更後（`--download-metadata`） |
|---|---|---|
| `dnf install tree`（通常） | 成功 | 成功 |
| `dnf install redis`（モジュール） | **失敗** | 成功（既定のストリーム 5 の 5.0.3） |
| `dnf module install redis:6` | **失敗**：`missing groups or modules: redis:6` | 成功（6.2.24） |
| `dnf module list` | 何も出ない | ストリームの一覧が出る |
| `dnf group list` | `No group data available` | 一覧が出る |
| `dnf updateinfo`（セキュリティ情報） | 何も出ない | 件数が出る |

現在の構成で `dnf install redis` を実行したときのエラー：

```text
No available modular metadata for modular package 'redis-6.2.24-3.module_el8.10.0+…',
it cannot be installed on the system
Error: No available modular metadata for modular package
```

以前に同じモジュールを有効にして入れたクライアントでは、`modules.yaml` がなくても入ることがあります（RHEL 8 の nginx:1.14 で確認済み）。dnf がクライアントに控えを残しているためです。**既存の VM で動いても、新しい VM では失敗する**ことがあるので注意してください。

## 含まれるメタデータの違い

| メタデータ | 用途 | 現在 | 変更後 | 変更後に `createrepo_c` を実行 |
|---|---|---|---|---|
| primary／filelists／other | パッケージの一覧と依存 | あり | あり | あり |
| **modules** | モジュールとストリーム | **なし** | あり | あり（引き継がれた。AlmaLinux 8 で確認） |
| group | `dnf group install` | なし | あり | **消える** |
| updateinfo | `dnf update --security`、`dnf updateinfo` | なし | あり | **消える** |

変更後の構成では、**`createrepo_c` を実行しないでください**。RHUI のメタデータがそのまま使えます。実行するとグループとセキュリティの情報が消えます。

## 切り替えの手順

クライアントを先に変えると 404 になり、dnf 全体が止まります。**Yum サーバを先に**変えます。

1. Yum サーバで `reposync` を実行する（下のコマンド）。すでにある RPM は取り直されない見込みです（推測）。
2. SELinux のラベルを付ける：`sudo restorecon -R /repo`（付いていないと 403。確認済み）。
3. 2 つの repo が 200 を返すことを `curl` で確かめる。
4. クライアントの repo 定義を変えて、`dnf clean all` と `dnf repolist` を実行する。
5. `dnf module list` が出ることを確かめる。
6. 全クライアントを切り替えたら、古い `/repo/RHEL8/repodata` を消す。それまでは残しておくと、未切り替えのクライアントも動きます。

```bash
for r in appstream baseos; do
  sudo dnf --releasever=8 reposync \
    --repoid=rhui-rhel-8-for-x86_64-$r-rhui-rpms \
    --download-path=/repo/RHEL8 \
    --download-metadata
done
sudo restorecon -R /repo

for r in appstream baseos; do
  curl -s -o /dev/null -w '%{http_code}\n' \
    http://172.21.128.9/RHEL8/rhui-rhel-8-for-x86_64-$r-rhui-rpms/repodata/repomd.xml
done
```

## 注意点

| # | 内容 | 確度 |
|---|---|---|
| 1 | **一部のパッケージだけを取るなら `--download-metadata` は向かない**。メタデータには全パッケージが載るので、RPM を置いていないものを入れようとすると失敗する | 確認済み |
| 2 | 全部を取ると容量が大きい。RHEL 8 は baseos 97GB、appstream 192GB、合計**約 290GB**（全版） | 確認済み（repoinfo） |
| 3 | `--newest-only` を付けると減らせるが、古い版の RPM がなくなる。既定でないストリームの RPM が残るかは確かめてから使う | 要確認 |
| 4 | メタデータと RPM は同時に更新する。RPM だけ足しても、クライアントからは見えない | 仕組みから |

必要なパッケージだけを取る運用を続けるなら、今の検証環境の方式（`dnf download` → repo ごとに `createrepo_c` → `modifyrepo_c` で `modules.yaml` を追加）を使います。スクリプトは `../scripts/rhel8-download.sh` で、RHEL 8 のクライアントでモジュールが入ることを確認済みです。

## RHEL 10 ではどうか

RHEL 10 にはモジュールがないので、「モジュールが入らない」問題は起きません（クライアント 10.2 で `No matching Modules`。確認済み）。

ただし、グループとセキュリティの情報は RHEL 10 でも `--download-metadata` がないと入りません（推測。同じ仕組みのため）。また、repo 全体を同期すれば 10.3 で増えた依存も一緒に取れるので、依存の取り漏れは起きにくくなります（推測）。

RHEL 10 の repo 定義は URL に版を直接書いているので、`--releasever=8` は付けません。
