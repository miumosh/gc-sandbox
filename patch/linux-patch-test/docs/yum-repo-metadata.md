# YUMサーバのリポジトリメタデータの設定について

## 1. 現在の手順

RHUIからRHEL8のリポジトリをYUMサーバにダウンロードする際、現在は以下のコマンドを使用しています。

**AppStream**

```bash
sudo dnf --releasever=8 reposync \
  --repoid=rhui-rhel-8-for-x86_64-appstream-rhui-rpms \
  --download-path=/repo/RHEL8
```

**BaseOS**

```bash
sudo dnf --releasever=8 reposync \
  --repoid=rhui-rhel-8-for-x86_64-baseos-rhui-rpms \
  --download-path=/repo/RHEL8
```

ダウンロード後、以下のコマンドでメタデータを作成しています。

```bash
createrepo_c /repo/RHEL8
```

この手順では、以下のディレクトリ構成となります。

```text
/repo/RHEL8/repodata
/repo/RHEL8/rhel-8-for-x86_64-appstream-rhui-rpms
/repo/RHEL8/rhel-8-for-x86_64-baseos-rhui-rpms
```

Azure環境のyumサーバの情報でも、上記構成になっております。

### 課題

この方法では、AppStreamで使用されるモジュールメタデータ（`modules.yaml`）が取得・配置されません。

## 2. モジュールメタデータを含める場合の手順

モジュールメタデータを含め、RHUI側のリポジトリメタデータをそのままYUMサーバに配置する場合は、`--download-metadata` オプションを付けてダウンロードする必要があります。

**AppStream**

```bash
sudo dnf --releasever=8 reposync \
  --repoid=rhui-rhel-8-for-x86_64-appstream-rhui-rpms \
  --download-path=/repo/RHEL8 \
  --download-metadata
```

**BaseOS**

```bash
sudo dnf --releasever=8 reposync \
  --repoid=rhui-rhel-8-for-x86_64-baseos-rhui-rpms \
  --download-path=/repo/RHEL8 \
  --download-metadata
```

この場合、以下のようにリポジトリごとにディレクトリが作成され、その配下にRPMパッケージとメタデータが配置されます。

```text
/repo/RHEL8/rhel-8-for-x86_64-appstream-rhui-rpms/Package
/repo/RHEL8/rhel-8-for-x86_64-appstream-rhui-rpms/repodata

/repo/RHEL8/rhel-8-for-x86_64-baseos-rhui-rpms/Package
/repo/RHEL8/rhel-8-for-x86_64-baseos-rhui-rpms/repodata
```

## 3. クライアント側の設定変更

この構成をクライアントから参照する場合、`google.cloud.repo` での local-repo の設定も、リポジトリごとのディレクトリを参照するように変更する必要があります。

### `google.cloud.repo` 設定例

**変更前**

```ini
[local-repo]
name=local-repo
baseurl=http://172.21.128.9/RHEL8
gpgcheck=1
enabled=1
```

**変更後**

```ini
[local-repo1]
name=local-repo1
baseurl=http://172.21.128.9/RHEL8/rhel-8-for-x86_64-appstream-rhui-rpms
gpgcheck=1
enabled=1

[local-repo2]
name=local-repo2
baseurl=http://172.21.128.9/RHEL8/rhel-8-for-x86_64-baseos-rhui-rpms
gpgcheck=1
enabled=1
```
