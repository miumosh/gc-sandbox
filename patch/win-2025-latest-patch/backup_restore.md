# パッチ適用前のバックアップと、万が一のリストア（GCE の Windows Server）

- 作成日: 2026-12-15
- 対象: GCE 上の Windows Server 2025（検証環境 `wpt-win`）
- 検証で実際に行ったのは **§3.1（停止して標準スナップショット）と §5.1（Terraform でのリストア）**。それ以外の方式は、Google Cloud のドキュメントに基づく手順で、**本検証では試していない**
- 出典は §8。ドキュメントの内容は 2026-12-15 に取得したもの

## 1. 方式の一覧と違い

| | 標準スナップショット | インスタントスナップショット | マシンイメージ | Backup and DR サービス | OS の中でアンインストール |
|---|---|---|---|---|---|
| 何を取るか | **ディスク 1 本** | ディスク 1 本 | **VM 全体**（全ディスク、マシンタイプ、メタデータ、ネットワークタグなど） | VM 全体（バックアッププランで定期的に） | — （当てた KB を外す） |
| 速さ | 数分（初回は全量。今回 100GB のディスクで約 4 分） | **数秒** | 数分〜 | 数分〜（スケジュール実行） | — |
| 整合性 | クラッシュ整合。Windows は `--guest-flush`（VSS）で**アプリ整合**にできる | クラッシュ整合のみ | クラッシュ整合 | クラッシュ整合／アプリ整合 | — |
| 保存場所 | Cloud Storage のマルチリージョン（例：asia）またはリージョン（例：asia-northeast1） | **ディスクと同じゾーン**（選べない） | マルチリージョンまたはリージョン | バックアップ保管庫（リージョン、別リージョン、マルチリージョン） | — |
| 元のディスクを消すと | **残る** | **一緒に消える** | 残る | 残る | — |
| 削除の保護 | なし（ごみ箱はプレビュー機能。既定 3 日） | なし | なし | **WORM（書き換え不可）と、最短保持期間の強制。保持期間中は誰も削除できない** | — |
| 戻し方 | ディスクを作り、ブートディスクを差し替える（または VM を作り直す） | ディスクを作り、差し替える（スナップショットから VM を直接は作れない） | **新しい VM を作る** | 新しい VM として復元する。ディスクだけを選んで復元することもできる | 「更新の履歴」から削除、または DISM |
| RPO／RTO（Google の表） | 数分〜数時間 | **数秒〜数分** | 数分〜数時間 | RPO はポリシーで決まる。RTO は数分〜数時間 | — |
| Google の位置づけ | 災害対策（DR） | **テスト用。災害対策ではない**（運用上の素早い復旧向け） | テスト、DR | DR | — |
| 料金（東京） | 10.19 円/GB・月（使用量だけ。増分） | 20.70 円/GB・月（pd-balanced と同じ単価。変更分だけ）＋ 1 回 7.96 円 | 保存量に応じた課金 | 保存料 ＋ 管理料（単価は料金ページで確認。未確認） | 0 円 |
| 戻る範囲 | ディスクの中身すべて（パスワード、ドメインの状態なども戻る） | 同左 | VM 全体 | VM 全体 | **その KB だけ**（SSU は戻らない） |

### 使い分け（パッチ適用の場合）

| 状況 | おすすめ |
|---|---|
| **停止できるサーバー（今回の検証）** | **VM を止めて標準スナップショット**（§3.1）。一番確実で、手順が簡単 |
| 止められないサーバー | **VSS 付きの標準スナップショット**（`--guest-flush`、§3.2）。読み取り専用になる注意あり |
| 複数ディスクの VM、VM の設定ごと戻したい | **マシンイメージ**（§3.3） |
| 本番の定常的なバックアップ、ランサムウェア対策、監査で削除できない保管が必要 | **Backup and DR サービス**（§3.4）。パッチ前だけでなく毎日の保護に使う |
| パッチ直後の「すぐ戻すかも」の保険 | インスタントスナップショット（§3.5）。**ただしディスクを消すと一緒に消えるので、それだけに頼らない** |
| パッチだけを外したい（OS は動いている） | OS の中でアンインストール（§5.5） |

## 2. 事前の確認（バックアップの前）

| # | 確認 | 方法 |
|---|---|---|
| 1 | 今のビルドと KB を記録する（戻した後の確認に使う） | `winver`、`Get-HotFix`（例：26100.33650） |
| 2 | 再起動待ちの更新がないこと | `Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'` が False |
| 3 | ディスクの構成（ブートディスクだけか、データディスクもあるか） | `gcloud compute instances describe wpt-win --zone=asia-northeast1-a --format="yaml(disks)"` |
| 4 | ドメインに参加しているか（§6 の注意） | `(Get-CimInstance Win32_ComputerSystem).PartOfDomain` |
| 5 | ローカル管理者のパスワードを控えておく | 戻すと、スナップショットの時点のパスワードに戻る |

## 3. バックアップの取り方

### 3.1 VM を止めて標準スナップショット（今回の方法。おすすめ）

**Terraform（検証環境）**

```bash
cd terraform
terraform apply -var vm_running=false                                      # 停止（約 40 秒）
terraform apply -var vm_running=false -var create_pre_patch_snapshot=true  # スナップショット（約 4 分）
terraform apply                                                            # 起動（tfvars に create_pre_patch_snapshot = true を書いておく）
```

**gcloud**

```bash
gcloud compute instances stop wpt-win --zone=asia-northeast1-a
gcloud compute snapshots create wpt-win-pre-patch-$(date +%Y%m%d) \
  --source-disk=wpt-win-boot --source-disk-zone=asia-northeast1-a \
  --storage-location=asia-northeast1
gcloud compute snapshots describe wpt-win-pre-patch-$(date +%Y%m%d) --format="value(status,storageBytes)"   # READY を確認
gcloud compute instances start wpt-win --zone=asia-northeast1-a
```

**GUI（Google Cloud コンソール）**

1. 「Compute Engine」→「VM インスタンス」→ `wpt-win` →「停止」。
2. 「Compute Engine」→「スナップショット」→「スナップショットを作成」。
3. 「ソースディスク」で `wpt-win-boot` を選び、「ロケーション」で「リージョン」→ `asia-northeast1` を選んで「作成」。
4. 状態が「準備完了（Ready）」になったら、VM を「開始」する。

検証の実測：停止 約 40 秒、スナップショット 約 4 分（100GB のディスク、使用量 約 27GB、保存サイズ 約 16GB）。

### 3.2 止めずに取る：VSS 付きの標準スナップショット（未検証）

```bash
gcloud compute snapshots create wpt-win-pre-patch-vss \
  --source-disk=wpt-win-boot --source-disk-zone=asia-northeast1-a \
  --storage-location=asia-northeast1 --guest-flush
```

- コンソールでは「アプリケーションと整合性のあるスナップショットを有効にする（Enable application consistent snapshot）」にチェックを入れる。
- Windows の VSS（ボリューム シャドウ コピー）を使い、書き込み中のデータを落ち着かせてから取る。GCE の Windows イメージには VSS 用のエージェント（`google-compute-engine-vss`）が入っている（`googet installed` で確認済み）。
- **制約（ドキュメントより）**：300 秒以内に終わらないと失敗する。対象は Persistent Disk だけ（Hyperdisk は不可）。**このスナップショットから作ったディスクのボリュームは読み取り専用になる**ことがあり、`diskpart` で属性を外す手順が案内されている。ブートディスクを戻す場合の動きは、本番の前に一度試しておく。

### 3.3 マシンイメージ（VM 全体。未検証）

```bash
gcloud compute machine-images create wpt-win-pre-patch-mi \
  --source-instance=wpt-win --source-instance-zone=asia-northeast1-a \
  --storage-location=asia-northeast1
```

- 全ディスクに加えて、マシンタイプ、メタデータ、ラベル、ネットワークタグなども保存される。メモリの中身、ローカル SSD のデータ、VM の名前や IP アドレスは含まれない。
- 動いたままでも取れるが、整合性はクラッシュ整合。確実にするなら停止してから取る。

### 3.4 Backup and DR サービス（定常のバックアップ。未検証）

コンソール：「Backup and DR」→「バックアップ保管庫（Backup vault）」を作る（最短保持期間を設定）→「バックアッププラン」を作る（頻度、時間帯、保持期間）→ VM `wpt-win` をプランに割り当てる。

- 保管庫は**書き換え不可（WORM）で、設定した保持期間中は、自分も他の人も Google も削除できない**。保持期間をロックすると、短くすることもできなくなる。
- 2026-11-01 から、保持期間を強制したバックアップがある保管庫を持つプロジェクトには、**プロジェクトの削除を防ぐロック（lien）が自動で付く**。検証用のプロジェクトで試すときは注意する。
- C3D、H3、A3、A4、Z3 のマシンタイプや、顧客指定の暗号鍵（CSEK）を使うディスクなどは対象外。

### 3.5 インスタントスナップショット（数秒。補助として）

```bash
gcloud compute instant-snapshots create wpt-win-boot-is \
  --source-disk=wpt-win-boot --zone=asia-northeast1-a
```

- 数秒で取れる。ただし、**元のディスクを削除すると一緒に消える**。ディスクと同じゾーンにしか置けない。1 ディスクあたり 32 個まで。
- **検証環境の Terraform の切り戻し（ディスクを作り直す方式）とは相性が悪い**。切り戻しでディスクが削除されると、インスタントスナップショットも消える。使うなら、§5.2 のように「新しいディスクを作って差し替え、元のディスクは残す」戻し方にする。

## 4. バックアップの確認

| 確認 | 方法 |
|---|---|
| 作成が完了したか | `gcloud compute snapshots describe <名前> --format="value(status)"` が READY |
| サイズ | `storageBytes`（今回 約 16GB） |
| 本当に戻せるか | **年に 1 回など、定期的に別の VM へリストアして起動を確かめる**（§5.3 で新しい VM を作れば、本番に影響しない） |

## 5. リストアの手順

戻した後は §7 の確認を行う。

### 5.1 Terraform でブートディスクを作り直す（検証環境。実施済み）

```bash
cd terraform
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform apply -var restore_from_snapshot=true            # 1 回目
terraform apply -replace=google_compute_disk.boot          # 2 回目以降（tfvars に restore_from_snapshot = true がある場合）
```

- ブートディスクと VM を削除して、スナップショットから作り直す。VM の名前、内部 IP（10.40.0.2）、メタデータは同じ。
- **実測：約 2 分 50 秒で SSH できる状態に戻った（2 回とも）**。ビルドは 26100.33650 に戻った。
- **今のディスク（パッチを当てた状態）は削除される**。残したいときは、先にそのディスクのスナップショットを取る。

### 5.2 gcloud でブートディスクを差し替える（元のディスクを残す方法）

```bash
ZONE=asia-northeast1-a
gcloud compute disks create wpt-win-boot-restored --zone=$ZONE \
  --source-snapshot=wpt-win-pre-patch --type=pd-balanced          # インスタントスナップショットなら --source-instant-snapshot=wpt-win-boot-is
gcloud compute instances stop wpt-win --zone=$ZONE
gcloud compute instances detach-disk wpt-win --zone=$ZONE --disk=wpt-win-boot
gcloud compute instances attach-disk wpt-win --zone=$ZONE --disk=wpt-win-boot-restored --boot
gcloud compute instances start wpt-win --zone=$ZONE
```

- 元のディスク（`wpt-win-boot`）は外れただけで残るので、原因調査や、やり直し（元に戻す）ができる。
- Terraform で管理している VM では、ディスクの名前が変わるので、次の `terraform plan` で差分が出る。検証環境では §5.1 を使う。

**GUI（Google Cloud コンソール）**

1. 「Compute Engine」→「ディスク」→「ディスクを作成」。「ソースの種類」を「スナップショット」にして `wpt-win-pre-patch` を選び、ゾーンを VM と同じ `asia-northeast1-a`、種類を「バランス永続ディスク」にして作成する。
2. 「VM インスタンス」→ `wpt-win` →「停止」。
3. `wpt-win` →「編集」→「ブートディスク」で今のディスクを「切断（Detach）」し、手順 1 のディスクを「ブートディスク」として接続して「保存」。
4. 「開始」する。

### 5.3 新しい VM として復元する（本番に触らずに確認したいとき）

```bash
# スナップショットから
gcloud compute disks create wpt-win-test-boot --zone=asia-northeast1-a --source-snapshot=wpt-win-pre-patch
gcloud compute instances create wpt-win-test --zone=asia-northeast1-a --machine-type=n2-custom-6-32768 \
  --disk=name=wpt-win-test-boot,boot=yes --subnet=wpt-subnet --no-address --shielded-secure-boot

# マシンイメージから（設定ごと）
gcloud compute instances create wpt-win-test --zone=asia-northeast1-a --source-machine-image=wpt-win-pre-patch-mi
```

- **同じコンピューター名の Windows が 2 台同時に動く**ことになる。ドメインに参加しているサーバーでは、本番と同じネットワークにつながないようにする（§6）。

### 5.4 Backup and DR サービスから（未検証）

コンソール：「Backup and DR」→ バックアップを選ぶ →「復元」。

- 「ワークロード全体の復元」：元の VM と同じ設定の、**新しい VM**ができる。
- 「ディスクを選んで復元」：新しいディスクとして復元する。
- 元の VM をその場で置き換える方法は、ドキュメントに記載がない。

### 5.5 OS の中でパッチだけ外す（VM のバックアップを使わない方法。未検証）

- GUI：「設定（Settings）」→「Windows Update」→「更新の履歴（Update history）」→「更新プログラムをアンインストールする（Uninstall updates）」→ KB5143580 →「アンインストール」→ 再起動。
- コマンド：SSU と LCU が一緒になったパッケージは、`wusa /uninstall` では外せないとされている。DISM でパッケージ名を指定して外す。
  ```powershell
  dism /online /get-packages /format:table | findstr RollupFix      # 例：Package_for_RollupFix~31bf3856ad364e35~amd64~~26100.34034.1.1
  dism /online /remove-package /packagename:Package_for_RollupFix~31bf3856ad364e35~amd64~~26100.34034.1.1
  ```
- **SSU（KB5134634）は外せない**。ビルドは一つ前の LCU に戻るが、完全に元どおりにはならない。
- OS が起動しない場合は、この方法は使えない（VM のバックアップから戻す）。

## 6. Windows ならではの注意

| 注意 | 内容 | 対処 |
|---|---|---|
| ドメインのコンピューターアカウント | ドメインに参加しているコンピューターは、既定で 30 日ごとにドメインとのパスワードを自動で変える。**それより古いバックアップから戻すと、ドメインに信頼されず、ドメインのユーザーでログオンできない**ことがある | ローカル管理者でログオンし、`Test-ComputerSecureChannel -Repair -Credential <ドメイン管理者>` で直す。**ローカル管理者のパスワードを必ず控えておく** |
| ドメインコントローラー | 古いスナップショットから戻すと、AD の複製が壊れる（USN ロールバック）おそれがある | DC はディスクのスナップショットで戻さない。AD 対応の方法（Windows Server バックアップのシステム状態など）で戻す |
| ローカルのパスワード | スナップショットの時点に戻る | 検証環境では、戻した後に `./rdp.sh --reset-password` でパスワードを作り直す |
| 同じ VM を 2 台動かす（§5.3） | コンピューター名と SID が同じになる | 本番のネットワークや、ドメインにつながないところで確認する |
| ライセンス認証 | GCE の公開イメージは KMS で認証する。戻しても再び認証される（検証でも問題なし） | — |

## 7. 戻した後の確認

| # | 確認 | 期待する結果（検証環境） |
|---|---|---|
| 1 | `winver` | バックアップの時点のビルド（26100.33650） |
| 2 | `Get-HotFix` | バックアップの時点と同じ（KB5143580、KB5137282 がない） |
| 3 | 再起動待ちの状態 | なし |
| 4 | サービス、アプリの起動 | 業務のサービスが動いている |
| 5 | イベントログ（システム） | 起動時に重大なエラーがない |
| 6 | （ドメイン参加の場合）`Test-ComputerSecureChannel` | True |
| 7 | 接続 | RDP、SSH で入れる |

## 8. 出典（2026-12-15 に取得）

| 内容 | URL |
|---|---|
| データ保護の方法の比較（RPO／RTO の表） | https://cloud.google.com/compute/docs/disks/data-protection |
| 標準スナップショット、アーカイブスナップショット | https://cloud.google.com/compute/docs/disks/snapshots |
| Windows の VSS 付きスナップショット（`--guest-flush`） | https://cloud.google.com/compute/docs/instances/windows/creating-windows-persistent-disk-snapshot |
| インスタントスナップショット | https://cloud.google.com/compute/docs/disks/instant-snapshots |
| マシンイメージ | https://cloud.google.com/compute/docs/machine-images |
| Backup and DR サービス | https://cloud.google.com/backup-disaster-recovery/docs/concepts/backup-dr |
| バックアップ保管庫 | https://cloud.google.com/backup-disaster-recovery/docs/concepts/backup-vault |
| VM のバックアッププラン | https://cloud.google.com/compute/docs/instances/backup-plans-for-instances |
| Backup and DR の料金 | https://cloud.google.com/backup-disaster-recovery/pricing （ツールでは中身を取れなかった。ブラウザで確認する） |

- Google Cloud のドキュメントの内容は、ツールで取得したページの要約と引用に基づく。
- §5.5 の「SSU と LCU が一緒になったパッケージは wusa /uninstall では外せない」、§6 のドメインに関する注意は、Microsoft の一般的な説明に基づくもので、本検証では確認していない。
- 料金の単価（スナップショット、インスタントスナップショット）は、Cloud Billing Catalog API で取得した東京の値。
