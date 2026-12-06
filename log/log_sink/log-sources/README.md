# log-sources: ログシンクのフィルタ検証用に「ログを出す」最小構成

Cloud Logging の整合性整理資料（非公開。git 管理外の `../.terraform/` に置いている）で論点になったログを、**実際に出す** ための最小構成。
この段階ではシンク・ログバケット・Pub/Sub（Datadog 転送）は作らない。まずログを出し、ログエクスプローラで `resource.type` やラベルを実ログで確かめてから、次の段階でシンクのフィルタ（現行案と修正案）を当てる。

まだ apply していない（`terraform plan` で 50 リソースの追加を確認済み）。

---

## 0. 命名規則

**`<sys>-<env>-<種別>-<連番>`**（例: `demo-h-web-01`、`demo-d-ilb-fr-01`）

| 要素 | 値 | 意味 |
|---|---|---|
| `sys` | `demo`（変数 `sys`） | システム識別子 |
| `env` | `h` / `d` | **h = 本番（東京 asia-northeast1）、d = 災対（大阪 asia-northeast2）**。両方を **同じプロジェクト** に置く |

- 全リソースの名前が `<sys>-<env>-` で始まるので、フィルタで `"demo-h-"` / `"demo-d-"` を条件にすれば環境ごとに振り分けられる（はず）かを検証できる。
- 地域は名前に入れない（h と d がそれぞれ 1 つの地域に対応するため）。地域で振り分ける条件（`location` など）と、名前で振り分ける条件を比べられる。
- VM の OS ディスクはインスタンス名と同じ名前になる（Compute Engine の既定）。データディスクは `<VM名>-data`。

| 種別 | 名前（h の例） |
|---|---|
| VPC / サブネット / プロキシ専用サブネット | `demo-h-vpc` / `demo-h-subnet-01` / `demo-h-proxy-subnet-01` |
| ファイアウォール | `demo-h-fw-allow-health-check` / `-allow-proxy` / `-allow-iap-ssh` / `-deny-8080` |
| VM | `demo-h-web-01`（a ゾーン）、`demo-h-web-02`（b ゾーン）、`demo-h-batch-01`（a ゾーン） |
| データディスク | `demo-h-web-01-data` |
| インスタンスグループ | `demo-h-ig-web-01`、`demo-h-ig-web-02` |
| 内部 ALB | `demo-h-ilb-fr-01`（転送ルール）、`-ilb-urlmap-01`、`-ilb-bes-01`、`-ilb-hc-01`、`-ilb-proxy-01`、`-ilb-ip-01` |
| Scheduler ジョブ | `demo-h-job-<VM>-stop` / `-start`（`<VM>` = `web-01` など）、失敗用 `demo-h-job-notfound-start` |
| Certificate Manager | `demo-h-cert-01`、`demo-h-cert-02` |
| CAS | `demo-h-ca-pool-01`、`demo-h-root-ca-01` |
| サービスアカウント | `demo-h-vm-sa`、`demo-h-scheduler-sa` |

---

## 1. 作るものと出るログ

| 整理資料の一覧No | 作るもの | 出るログ | 確かめたいこと（整理資料の論点） |
|---|---|---|---|
| 11 | VM 3 台（e2-micro、外部 IP なし） | Admin Activity（作成・起動・停止）、System Event（`guestTerminate`：OS からの shutdown） | `resource.type="gce_instance"` のラベルは `zone` で、`location` ではないこと（C1） |
| 12 | データディスク | Admin Activity | `/disks/demo-h-` で OS ディスクもデータディスクも拾えること |
| 5 | サブネット（VPC Flow Logs：5 秒集約、サンプリング 1.0、メタデータ全部） | `compute.googleapis.com/vpc_flows` | `resource.type="gce_subnetwork"` と `subnetwork_name` ラベル |
| 6 | ファイアウォール 4 本（全部ログ有効） | `compute.googleapis.com/firewall`（ALLOWED / DENIED） | DENIED だけを Datadog に送るフィルタ（K6） |
| 8 | リージョン内部 ALB（リクエストログ全件） | `loadbalancing.googleapis.com/requests` | `resource.type="internal_http_lb_rule"` のラベルは `region` で、`location` ではないこと（C1・D3 の取りこぼし） |
| 21 / 8 | 非マネージド IG 2 つ、ヘルスチェック（ログ有効） | `compute.googleapis.com/healthchecks` | `resource.type="gce_instance_group"`、`location` がゾーンの値（`asia-northeast1-a`）になること（C1） |
| 25 | Scheduler ジョブ 7 本（VM 3 台 × stop/start ＋ 存在しない VM を起動する失敗用） | `cloudscheduler.googleapis.com/executions`（AttemptFinished、失敗時は ERROR） | `job_id` で振り分けられること。`location` ラベルに一致するか |
| 23 | Certificate Manager 自己管理証明書（リージョン）2 枚: 有効期間 20 日と 3 時間 | Admin Activity、`certificatemanager.googleapis.com/certificates_expiry`（【要確認】） | 期限ログのどのフィールドに証明書名が入るか（整理資料 12章 No.6） |
| 24 | CAS: CA プール（DevOps 階層）とルート CA。プロジェクトの監査設定で `privateca.googleapis.com` の **DATA_WRITE** を有効化 | Admin Activity（プール・CA 作成）、Data Access（証明書発行 `CreateCertificate`） | 発行が DATA_WRITE として記録されること（B4・7.5） |

試験用の通信は `batch-01` の起動スクリプトが出す: 5 秒ごとに LB の VIP（サブネットの `.100`）へ HTTP、60 秒ごとに `web-01:8080` へ接続（拒否ルールに当たって DENIED のログになる）。環境ごとに `enable_test_traffic = false` で止められる。

### h と d（災対）

- 作るのは **h の環境一式** と、**d の識別子を持つ Scheduler ジョブ 1 本だけ**（`dr_probe.tf`）。
  - `demo-d-job-probe-01`（大阪 `asia-northeast2`）。SA は `demo-d-scheduler-sa`（`roles/compute.viewer`）
  - 大阪のゾーンの VM 一覧を GET するだけの読み取りジョブ。手動で実行すると成功（AttemptFinished、INFO）のログが出る
- 同じプロジェクトに `demo-h-job-*`（東京）と `demo-d-job-probe-01`（大阪）が並ぶので、次の条件で h / d を振り分けられるかを確かめられる。
  - 名前の接頭辞: `resource.labels.job_id=~"^demo-h-"` / `"^demo-d-"`（整理資料 7.1・7.2）
  - 地域: `resource.labels.location="asia-northeast1"`（現行のパラシのフィルタ。d が入らないこと、h のどのログが漏れるか。C1・C2）
- d の環境一式が必要になったら、`terraform.tfvars` の `envs` に d を足せば `modules/env` で同じ構成が作られる（`terraform.tfvars.example` にコメントで用意してある）。

### 作らないもの（理由）

| 一覧No | 対象 | 作らない理由 |
|---|---|---|
| 3 | Policy Denied | VPC Service Controls や拒否ポリシーが必要で、最小構成に入らない |
| 4 / 15 | Pub/Sub（Datadog 転送）、Data Access の広い有効化 | 次の段階（シンクの検証）で作る |
| 13 | Backup and DR | バックアップ保管庫は最小保持期間があり、すぐ消せない。必要なら別に追加する |
| 22 | Cloud KMS | キーリングは削除できず、検証のたびにプロジェクトに残る |
| 26 | Oracle Autonomous AI Database | Marketplace の契約が必要で、検証用に作れない |
| 17〜19 | IAM / SCC | プロジェクト共通のログ。IAM の変更は apply 時に Admin Activity として出る。SCC は組織が必要 |

---

## 2. ファイル

| ファイル | 内容 |
|---|---|
| `versions.tf` | provider（google 7.x、tls 4.x）。ローカル state |
| `variables.tf` | `sys`、`envs`（環境ごとの地域・ゾーン・CIDR・CA の有無）、証明書の有効期間など |
| `apis.tf` | プロジェクト共通: API の有効化（destroy では無効化しない）、`privateca` の Data Access（DATA_WRITE）設定 |
| `main.tf` | 環境ごとに `modules/env` を呼ぶ（既定は h だけ） |
| `dr_probe.tf` | d の識別子を持つ Scheduler ジョブ 1 本と、その SA |
| `modules/env/network.tf` | VPC、サブネット（Flow Logs）、プロキシ専用サブネット、ファイアウォール（ログ有効） |
| `modules/env/compute.tf` | VM、データディスク、IG |
| `modules/env/lb.tf` | 内部 ALB 一式（リクエストログ・ヘルスチェックログ） |
| `modules/env/scheduler.tf` | Scheduler ジョブ（年 1 回のスケジュール。検証では手動で実行する） |
| `modules/env/certmgr.tf` | 自己署名証明書を Certificate Manager にアップロード |
| `modules/env/cas.tf` | CA プール、CA |

---

## 3. 前提・注意

- **state に秘密鍵が入る**: 証明書の秘密鍵（tls provider で生成）が `terraform.tfstate` に入る。state は `.gitignore` 済み。
- **監査設定**: `google_project_iam_audit_config` はサービス単位で上書きする。このプロジェクトには既存の `auditConfigs` が無いことを 2026-12-03 に確認した。destroy すると `privateca` の設定も消える。
- **CA の削除**: `skip_grace_period = true` で即時削除する。CA プールの名前を削除後すぐ再利用できるかは【要確認】（できなければ `-01` を変える）。
- **Scheduler**: スケジュールは毎年 1/1 0:00（JST）。年をまたいで環境を残すと、VM の停止ジョブ・起動ジョブが実際に動く。
- **既存の `default` VPC**: このプロジェクトには以前から `default` VPC（自動作成、0.0.0.0/0 の SSH/RDP 許可ルール付き）がある。この構成では使わない。フィルタの検証で `default` 側のログが混ざらないかも見る。
- **SSH**: `guestTerminate` を出すには VM の中で `sudo shutdown -h now` を実行する。gcloud 既定の鍵はパスフレーズ付きで使えないので、一時的な鍵を使い、IAP 経由で接続する（このリポジトリの過去の検証と同じ方法）。

---

## 4. 料金（概算。apply 前に SKU で確認する）

h の環境一式＋d の Scheduler 1 本の場合。

| 項目 | 目安 |
|---|---|
| e2-micro × 3 | 約 $0.01 / 台 / 時 |
| 内部 ALB（転送ルール・プロキシ） | 約 $0.025 / 時〜（プロキシの台数で変わる） |
| CAS DevOps CA × 1 | $0.66 / 日（秒単位で課金。過去の検証 `certificate/cas-cert-lb/COST.md`）＋ 発行 1 枚 $0.30 |
| ディスク 10 GB × 4 | 月額の日割りでわずか |
| Scheduler 8 ジョブ（h 7 本＋d 1 本） | 請求先アカウントで 3 本まで無料、超過分は $0.10 / ジョブ / 月 |
| Certificate Manager 2 枚 | 【要確認】 |
| Cloud Logging 取り込み | Flow Logs（5 秒集約・全件）とリクエストログ（5 秒ごと）が主。月 50 GiB の無料枠に収まる見込み |

合計は 1 日あたり数ドル程度の見込み。apply の前に Cloud Billing Catalog API の SKU で単価と日割りの有無を確認し、`COST.md` にまとめる。

---

## 5. 検証の手順（apply 後）

1. 各ログをログエクスプローラで 1 件ずつ出し、`resource.type`・`resource.labels`・名前の入るフィールドを記録する（整理資料 12章 No.4〜7）。
2. CAS で証明書を 1 枚発行して DATA_WRITE を出す: `gcloud privateca certificates create --issuer-pool=demo-h-ca-pool-01 --issuer-location=asia-northeast1 --generate-key --key-output-file=<スクラッチ> --cert-output-file=<スクラッチ> --dns-san=test.example.internal`
3. Scheduler を手動で実行する: `gcloud scheduler jobs run <ジョブ名> --location=asia-northeast1`（stop → start、`demo-h-job-notfound-start` で ERROR）。d は `gcloud scheduler jobs run demo-d-job-probe-01 --location=asia-northeast2`
4. `web-01` / `web-02` を両方止めて、ヘルスチェックの UNHEALTHY 遷移と LB の 5xx を出す。
5. `cert-02` が期限切れになった後に `certificates_expiry` が出るかを見る（出る時刻を記録）。
6. 整理資料の現行フィルタ（2.3）と修正案（7.1・7.4）を、命名を `demo-h-` / `demo-d-` に読み替えてログエクスプローラで当て、どのログが入る・漏れるかを表にする。
7. 次の段階: ログバケット・シンク・Pub/Sub を作って、実際のルーティングで h / d（`demo-d-job-probe-01`）の振り分けを確かめる。
8. 結果を `RESULTS.md` / `knowledge.md` / `HISTORY.md` / `COST.md` に書いてから `terraform destroy`。

```sh
cp terraform.tfvars.example terraform.tfvars   # project_id を書く
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform init
terraform plan -out=tfplan
```

## 追加検証（extras.tf）の片付けの注意

- **KMS のキーリングは削除できない**（GCP の仕様。料金はかからない）。鍵は destroy するとキーバージョンが「破棄予定」になり、24 時間後に破棄される（破棄予定の間は料金がかかる場合がある）。同じ名前のキーリングは作り直せない。
- **Backup and DR のボールトは、バックアップの最小強制保持期間（1 日）が過ぎるまで削除できない**。最後のバックアップは 2026-12-03 23:57 UTC なので、destroy できるのは 2026-12-04 23:57 UTC 以降。
- CMEK のディスクを持つ VM は、CMEK 非対応のボールトにバックアップできない（バックアップ対象は batch-01、CMEK ディスクは web-02 に付けている）。
