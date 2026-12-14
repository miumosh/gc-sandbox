# RHEL 8.8 GCE ブートディスク拡張手順

GCE 上の RHEL 8.8 VM でブートディスク（システム領域）を拡張したときに、OS 側で行う反映手順をまとめる。
VM は急ぎのため gcloud CLI で構築した（Terraform 管理外）。

- 作成日: 2026-12-11
- 状態: 手順は整理済み。拡張の実機確認はユーザーが手動で行う（未実施）

## 1. 環境

| 項目 | 値 |
|---|---|
| プロジェクト | miumosh-sb-test01 |
| VM | `rhel88-vm`（asia-northeast1-a / e2-medium / 内部 IP 10.0.0.2 / 外部 IP なし） |
| イメージ | `rhel-8-8-sap-v20261202`（project: `rhel-sap-cloud`、family: `rhel-8-8-sap-ha`） |
| ブートディスク | pd-balanced 30GB |
| ネットワーク | `test01-vpc` / `test01-subnet-01` (10.0.0.0/16) |
| ファイアウォール | `test01-allow-iap-ssh`（35.235.240.0/20 → tcp:22、tag `iap-ssh`） |
| メタデータ | `enable-oslogin=FALSE`、`block-project-ssh-keys=TRUE` |

### 構築コマンド

```bash
gcloud compute firewall-rules create test01-allow-iap-ssh \
  --network=test01-vpc --direction=INGRESS --action=allow --rules=tcp:22 \
  --source-ranges=35.235.240.0/20 --target-tags=iap-ssh

gcloud compute instances create rhel88-vm --zone=asia-northeast1-a --machine-type=e2-medium \
  --subnet=test01-subnet-01 --no-address --tags=iap-ssh \
  --image=rhel-8-8-sap-v20261202 --image-project=rhel-sap-cloud \
  --boot-disk-size=30GB --boot-disk-type=pd-balanced \
  --metadata=enable-oslogin=FALSE,block-project-ssh-keys=TRUE --shielded-secure-boot
```

### 補足

- **RHEL 8.8 の公開イメージは SAP 版しかない**（2026-12 時点）。通常の `rhel-8` family は最新の 8.10 になり、Rocky / Alma にも 8.8 の公開イメージはない。SAP 版はライセンス料が上乗せされ、e2-medium で概算 月 $70〜100。
- **OS Login は使えない**。プロジェクトが組織配下に入ったため、gmail アカウントには組織側で `roles/compute.osLoginExternalUser` が必要になる。しかしドメイン制限で付与できないので、OS Login を無効にしてメタデータ鍵方式にした。
- **yum は外部に出られない**。外部 IP も Cloud NAT もないため、RHUI リポジトリに到達しない。パッケージを入れるときは Cloud NAT が必要。

## 2. ログイン方法

```bash
gcloud compute ssh rhel88-vm --zone=asia-northeast1-a --tunnel-through-iap
```

- IAP トンネル経由で接続する。
- `block-project-ssh-keys=TRUE` なので、gcloud は鍵をプロジェクト全体ではなく **この VM のメタデータだけ** に登録する。
- ユーザー名はローカルのユーザー名になり、sudo が使える。

## 3. 事前調査結果（OS 内部）

| 項目 | 結果 |
|---|---|
| OS | Red Hat Enterprise Linux release 8.8 (Ootpa)、kernel 4.18.0-477.182.1.el8_8 |
| パーティションテーブル | **GPT** |
| 構成 | `sda1` 200M vfat `/boot/efi`、`sda2` 29.8G **xfs** `/`（**LVM なし**） |
| ツール | `parted-3.2`、`xfsprogs-5.0.0`、`gdisk`、`partprobe` あり。`growpart`（cloud-utils-growpart）は**なし** |
| 自動拡張 | `google-disk-expand.service` が有効。**起動時に** パーティションと FS を自動で拡張する |

初回起動時のログ（20GB のイメージが 30GB ディスクに自動で拡張された）:

```
gce-disk-expand: Resizing disk /dev/sda2
gce-disk-expand: Moving GPT header for /dev/sda with sgdisk.
gce-disk-expand: Resizing /dev/sda partition 2 with parted.
google_disk_expand[656]: Checking if filesystem on /dev/sda2 needs resizing
```

→ 再起動すれば自動で反映されるはず（未検証）。**再起動せずにオンラインで反映する** 場合は、次の手動手順を使う。

## 4. 拡張手順（オンライン）

### 4.0 ディスク拡張（ローカル端末から）

```bash
gcloud compute disks resize rhel88-vm --size=40GB --zone=asia-northeast1-a
```

ディスクは縮小できないので、サイズの指定は慎重に。

### 4.1 OS がディスクサイズの変更を認識したか確認

```bash
lsblk
```

`sda` が新しいサイズ（例: 40G）になっていればよい。古いサイズのままなら再スキャンする。

```bash
echo 1 | sudo tee /sys/class/block/sda/device/rescan
```

### 4.2 パーティション拡張

```
sudo parted /dev/sda
(parted) print
```

GPT のバックアップヘッダが旧ディスクの末尾に残っているので、次の警告が出る。**`Fix`** と答える。

```
Warning: Not all of the space available to /dev/sda appears to be used, you can fix the GPT to use all of the space ...
Fix/Ignore? Fix
```

```
(parted) resizepart 2
```

`/` がマウント中なので確認が出る。**`Yes`** と答え、End に **`100%`** を指定する。

```
Warning: Partition /dev/sda2 is being used. Are you sure you want to continue?
Yes/No? Yes
End?  [32.2GB]? 100%
```

```
(parted) print     ← パーティション 2 の End が新しいディスクサイズの近くになったか確認
(parted) quit
```

### 4.3 カーネルにパーティションテーブルを再読み込みさせる

```bash
sudo partprobe /dev/sda
lsblk          # sda2 が拡張されたか確認
```

### 4.4 ファイルシステム拡張

xfs はマウントしたまま拡張できる（縮小はできない）。

```bash
sudo xfs_growfs -d /
df -hT /
```

## 5. 当初の想定手順から変えた点

| 当初 | 修正後 | 理由 |
|---|---|---|
| `sudo parprobe /dev/sda` | `sudo partprobe /dev/sda` | タイプミス |
| （なし） | 最初の `print` で `Fix` と答える | GPT のバックアップヘッダを新しい末尾に移すため |
| （なし） | `resizepart` で `Yes` と答える | マウント中のパーティションなので確認が出る |
| （なし） | 4.1 の `lsblk` 確認を追加 | 拡張を認識していないと parted で空き領域が見えないため |

## 6. 参考: 別の方法

- `growpart /dev/sda 2` を使えば対話なしで実行できるが、`cloud-utils-growpart` が未導入で、NAT がないため入れられない。
- 再起動すれば `google-disk-expand` が自動で拡張する（未検証）。

## 7. 削除

```bash
gcloud compute instances delete rhel88-vm --zone=asia-northeast1-a
gcloud compute firewall-rules delete test01-allow-iap-ssh
```

- 2026-12-11 削除済み（VM・ブートディスク（autoDelete=true、削除時 50GB）・FW ルール）。
- `test01-vpc` / `test01-subnet-01` は 2026-12-07 にコンソールから作成した既存リソースのため残している。

## 8. 手動確認結果（ユーザー記入欄）

- 実施日:
- 拡張前 → 拡張後サイズ:
- 出たプロンプト / 想定との差異:
- `df -hT /` 結果:
