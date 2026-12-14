# Windows Server 2025：カタログからの手動パッチ適用の検証

Microsoft Update Catalog からダウンロードした最新のパッチを手動で当てられるか、また足りない KB がないかを、GCE 上の Windows Server 2025 で確認する。

- 作成日: 2026-12-14
- 状態: **CLI での検証は完了（T0〜T8）。パッチを当てる前の状態に切り戻し済みで、手作業の GUI 手順の確認（T9）待ち**（VM は稼働中）
- 料金: [COST.md](COST.md)／経緯: [HISTORY.md](HISTORY.md)／結果: [RESULTS.md](RESULTS.md)（検証後）
- カタログの検索方法と、最新であることの公開情報: [docs/latest-patch-sources.md](docs/latest-patch-sources.md)
- **当てるべきパッチ: [patch-reccomends.md](patch-reccomends.md)**／**ナレッジ（最新パッチの調べ方など）: [knowledge.md](knowledge.md)**
- **GUI の手順書: [patching-gui.md](patching-gui.md)**
- **バックアップとリストア: [backup_restore.md](backup_restore.md)**（スナップショット、マシンイメージ、Backup and DR などの比較）
- **Cloud Storage 経由の持ち込み: [gcs-transfer.md](gcs-transfer.md)**（バケット `gs://miumosh-sb-test01-wpt-kb` は gcloud で作成。Terraform の管理外）／**RDP 接続: [connection-rdp.md](connection-rdp.md)**（`scripts/rdp.sh` で 1 コマンド）

## 1. 全体像

```
   Microsoft Update Catalog / Windows Update
                 │
           Cloud NAT（wpt-nat）
                 │
 ┌─ wpt-subnet 10.40.0.0/24（wpt-vpc）────────────────┐
 │  wpt-win  Windows Server 2025 Datacenter              │
 │   n2-custom-6-32768、ブートディスク 100GB pd-balanced │
 │   外部 IP なし                                       │
 └──────────────────────────────────────────────────────┘
        ↑ IAP（35.235.240.0/20）から tcp:22（SSH）、tcp:3389（RDP）だけ許可
   ローカル端末：CLI は SSH、GUI は RDP（どちらも IAP トンネル経由）

 スナップショット wpt-win-pre-patch（東京リージョンに保存）
   ← パッチを当てる前に VM を止めて取る。切り戻しはここからディスクを作り直す
```

## 2. 前提と判断

| # | 項目 | 判断 | 理由 |
|---|---|---|---|
| 1 | イメージ | `windows-cloud/windows-server-2025-dc-v20261026`（依頼どおり） | **このイメージは DEPRECATED 状態**（後継は v20261117、最新は v20261210）。DEPRECATED のイメージは警告が出るだけで、VM は作れる |
| 2 | マシンタイプ | `n2-custom-6-32768`（依頼どおり。6 vCPU／32GB） | N2 カスタムの条件（vCPU は偶数、1 vCPU あたり 0.5〜8GB）を満たす |
| 3 | ブートディスク | **100GB、pd-balanced**（イメージの既定は 50GB） | LCU の MSU だけで約 2.5GB あり、展開とコンポーネントストアの増加で数 GB〜10GB 以上使うことがある。容量不足で失敗すると検証にならないため、余裕を持たせた |
| 4 | ネットワーク | 専用の VPC。Cloud NAT でインターネットに出る。外部 IP なし | カタログからダウンロードするため。default VPC は 0.0.0.0/0 からの SSH／RDP を許可しているので使わない |
| 5 | 接続 | IAP 経由。CLI 作業は **SSH**、GUI 作業は **RDP**。SSH は、GCE のエージェントが Windows Server 2025 標準の OpenSSH に対応していなかったため、**起動スクリプト（`terraform/startup.ps1`）で sshd の起動、ファイアウォールの許可、鍵の登録を行う**（経緯は RESULTS の補足） | gmail アカウントは組織のドメイン制限で OS Login を使えない。RDP のパスワードは `gcloud compute reset-windows-password` で作る |
| 6 | **自動更新を止める** | 初回起動時（sysprep の specialize）に、ポリシー `NoAutoUpdate=1` を設定する | NAT で Windows Update に届くので、放っておくと検証の途中で最新 LCU が自動で入り、スナップショットの前提が崩れる。手動のスキャンとインストールはできる。本番の閉域サーバーでも自動更新は止めているはずなので、条件としてもずれない |
| 7 | パッチの取得 | **VM 上でカタログから直接ダウンロード**（CLI では `curl.exe`、GUI ではブラウザ（Edge）） | 依頼の「カタログから取得」をそのまま再現する |
| 8 | パッチの適用（CLI 検証） | SSH から `DISM /Online /Add-Package`（MSU を 1 つのフォルダに置いて、まとめて入れる） | MSU をダブルクリックしたときに動く WUSA は、リモートのセッション（SSH など）からは使えない。DISM は Microsoft の手順にある方法の 1 つ |
| 9 | パッチの適用（GUI 手順） | MSU を**チェックポイント（KB5043080）→ 本体（KB5143580）の順に**ダブルクリック（WUSA）。または管理者の PowerShell で DISM | KB5143580 の記事にある 2 つの方法。手順書には両方書き、どちらで試すかは手作業のときに選べるようにする |
| 10 | 当てるパッチ | **OS の LCU：KB5143580**（26100.34034、2026-12-10 の OOB。チェックポイント KB5043080 付き）と、**.NET Framework の LCU：KB5137282**（2026-12-08） | 2026-12-14 時点の最新（根拠は [docs/latest-patch-sources.md](docs/latest-patch-sources.md)） |
| 11 | 不足 KB の確認 | 当てた後で、Windows Update エージェント（COM API）のスキャンだけを行う（インストールはしない）。Microsoft Update（Windows 以外の Microsoft 製品）も含める | WU のスキャンの結果を「本来入るべきもの」として、手動で当てた結果と比べる |
| 12 | スナップショット | **VM を止めてから**、Terraform で取る（`create_pre_patch_snapshot=true`）。保存先は東京リージョン | 止めればディスクの整合性を確実に取れる（Windows の VSS には頼らない） |
| 13 | 切り戻し | Terraform で、ブートディスクをスナップショットから作り直す（`restore_from_snapshot=true`）。ディスクと VM を作り直す | GC のリソースは Terraform で管理する（依頼）。2 回目以降の切り戻しは `-replace` を使う（§4） |

## 3. 検証項目

| No | 内容 | 確認すること |
|---|---|---|
| T0 | 構築直後の状態を記録 | OS のビルド（UBR）、`Get-HotFix`、`DISM /Get-Packages`（LCU と SSU）、.NET のバージョン、自動更新の設定、ディスクの空き |
| T1 | パッチを当てる前の WU スキャン（インストールしない） | イメージ（2026-10 作成）に足りないもの。「本来入るべきもの」の一覧 |
| T2 | VM を止めてスナップショットを取り、起動する | スナップショットの状態、サイズ |
| T3 | カタログの検索とダウンロード（VM 上で `curl.exe`） | ダウンロード URL、サイズ、SHA-1 がファイル名と一致するか |
| T4 | 適用：OS の LCU（チェックポイントと本体を一緒に）→ 再起動 → .NET の LCU | DISM の結果、再起動の回数、かかった時間、ビルドが 26100.34034 になるか |
| T5 | **適用後の WU スキャン（インストールしない）** | **残った更新（＝カタログから取るべきだったのに取っていない KB）**。OS／.NET 以外（Defender の定義ファイル、MSRT、Edge など）は分けて整理する |
| T6 | チェックポイントを入れずに本体だけを当てるとどうなるか | イメージには既に KB5043080 が入っているはずなので、本体だけで入るかを確認する（T0 で入っているかどうかを見てから判断） |
| T7 | GUI の手順書（`patching-gui.md`）を作る | T3〜T5 を、ブラウザと MSU のダブルクリックの手順に書き直す |
| T8 | **スナップショットから切り戻す**（Terraform） | ビルドが元（T0 の値）に戻ったか。RDP のパスワードと SSH がそのまま使えるか |
| T9 | 手作業で GUI 手順を試す（ユーザーが実施） | 手順書のとおりにできるか |
| T10 | 後片付け（**承認を得てから** `terraform destroy`。スナップショットも消える） | |

T6 は、T4 の前にスナップショットへ戻して試す（T4 の後だと本体が入った状態になってしまう）。T4 と T6 の順番は T0 の結果を見て決める。

## 4. 構築・切り戻しの手順

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # project_id と鍵のパスを設定
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform init && terraform apply

# スナップショット（T2）：止めてから取り、起動する
terraform apply -var vm_running=false
terraform apply -var vm_running=false -var create_pre_patch_snapshot=true
terraform apply -var create_pre_patch_snapshot=true

# 切り戻し（T8）：ブートディスクをスナップショットから作り直す（VM も作り直す）
terraform apply -var create_pre_patch_snapshot=true -var restore_from_snapshot=true
# 2 回目以降の切り戻し
terraform apply -var create_pre_patch_snapshot=true -var restore_from_snapshot=true -replace=google_compute_disk.boot
```

- `create_pre_patch_snapshot=true` は、スナップショットを取った後も付け続ける（外すとスナップショットが消える）。手順を進めるときは、`terraform.tfvars` に書いておく方がよい。
- VM を作り直しても、名前とメタデータは同じ。Windows のユーザーとパスワードはディスクの中にあるので、スナップショットを取った時点のものに戻る。

## 5. 接続

```bash
# SSH（CLI 作業）
ssh -i <秘密鍵> -o ProxyCommand='gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=asia-northeast1-a' wptadmin@wpt-win

# RDP（GUI 作業）：パスワードを作り、トンネルを張ってから、リモートデスクトップで localhost:13389 に接続
gcloud compute reset-windows-password wpt-win --user=wptadmin --zone=asia-northeast1-a
gcloud compute start-iap-tunnel wpt-win 3389 --local-host-port=localhost:13389 --zone=asia-northeast1-a
```

詳しくは [connection-rdp.md](connection-rdp.md)。RDP は `scripts/rdp.sh --reset-password`（初回）／`scripts/rdp.sh` で接続できる。
