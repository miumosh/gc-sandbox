# log-sources 検証結果

- apply: 2026-12-03 16:20 UTC（50 リソース。h の環境一式＋d の Scheduler ジョブ 1 本）
- 作業ユーザー: プロジェクトのオーナー（組織の権限なし）。プロジェクトは組織に所属（ドメイン制限などの既定の組織ポリシーあり）。apply は組織ポリシーで拒否されなかった
- 時刻はすべて UTC
- 前提: **東京（asia-northeast1）＝h（本番）、大阪（asia-northeast2）＝d（災対）**。同じプロジェクトに同居する
- 整理資料のフィルタは、名前を `demo-h-` に読み替えて当てた（ステークホルダーの VM 名の接頭辞 → `demo-h-web` / `demo-h-batch`）

---

## 1. 出たログと resource のラベル（整理資料 12章 No.4〜7 の答え）

| ログ | resource.type | resource.labels（地域・名前に関係するもの） | 地域ラベル |
|---|---|---|---|
| 内部 ALB リクエスト | `internal_http_lb_rule` | `forwarding_rule_name`、`url_map_name`、`backend_target_name`、`target_proxy_name`、`network_name`、`region` | **`region`**（`location` は無い） |
| ヘルスチェック | `gce_instance_group` | `instance_group_name`、`instance_group_id` | **`location` = ゾーン**（`asia-northeast1-a`） |
| VPC Flow Logs | `gce_subnetwork` | `subnetwork_name`、`subnetwork_id` | `location` = リージョン（`asia-northeast1`） |
| Firewall Rules Logging | `gce_subnetwork` | 同上（ルール名は `jsonPayload.rule_details` 側） | `location` = リージョン |
| Scheduler 実行 | `cloud_scheduler_job` | `job_id` | `location` = リージョン（h は `asia-northeast1`、d は `asia-northeast2`） |
| 監査: VM | `gce_instance` | `instance_id` だけ（名前は `protoPayload.resourceName`） | **`zone`** |
| 監査: ディスク | `gce_disk` | `disk_id` | `zone` |
| 監査: IG | `gce_instance_group` | | |
| 監査: リージョンの LB 部品・サブネット・アドレス | `gce_backend_service`、`gce_subnetwork`、`gce_reserved_address`、`api`（URL マップ・プロキシ・ヘルスチェック） | | **`location` = リージョン** |
| 監査: 転送ルール | `gce_forwarding_rule` | `forwarding_rule_id` | **`region`** |
| 監査: VPC・ファイアウォールルール | `gce_network`、`gce_firewall_rule` | `firewall_rule_id` など | なし（グローバル） |
| 監査: Certificate Manager | `audited_resource` | `service`、`method` | なし（`resourceName` に `locations/asia-northeast1/certificates/<名前>`） |
| 監査: CAS の証明書発行（Data Access） | `audited_resource` | `service`、`method` | なし（`resourceName` = `.../caPools/<プール名>/certificates`） |

- 整理資料の C1（`location` の完全一致で LB・ヘルスチェックが漏れる）は **実ログで確認できた**。LB は `region`、ヘルスチェックは `location` がゾーンの値になる。
- CAS の証明書発行は **Data Access の DATA_WRITE**（`CreateCertificate`、severity INFO）として、DATA_WRITE を有効にしたら記録された。`resourceName` にプール名が入るので、`/caPools/demo-h-` で拾える。

---

## 2. フィルタの比較（16:20〜16:31 のログ。件数）

`cur` = 現行のパラシ（整理資料 2.3）、`new` = 修正案（7.1）、`d` = 7.2 相当（`demo-d-`）

| 分類 | 全件 | cur | new | d | 読み取れること |
|---|---|---|---|---|---|
| LB リクエスト | 66 | **0** | 66 | 0 | 現行は LB を全部取りこぼす（C1） |
| ヘルスチェック | 10 | **0** | 10 | 0 | 現行は全部取りこぼす（C1） |
| VPC Flow Logs | 378 | 378 | 378 | 0 | どちらも入る |
| Firewall ログ | 343 | 343 | 343 | 0 | どちらも入る |
| Scheduler 実行（h） | 10 | 10 | 10 | 0 | 現行は `location` で入る |
| Scheduler 実行（d、大阪） | 2 | 0 | 0 | 2 | **名前でも地域でも h から分けられた** |
| 監査: VM | 20 | 19 | 20 | 0 | 現行の漏れ 1 件は、存在しない VM（`demo-h-notfound`）への start |
| 監査: ディスク | 2 | 2 | 2 | 0 | |
| 監査: IG | 6 | **0** | 6 | 0 | 現行に IG の条件が無い |
| 監査: LB 部品 | 16 | 12 | **11** | 0 | 現行は `location`（東京）に一致した分だけ入る（URL マップ・プロキシ・バックエンド・ヘルスチェック・アドレス。転送ルール `gce_forwarding_rule` はラベルが `region` なので漏れる。4 件）。修正案は **プロキシ（`/targetHttpProxies/`）・アドレス（`/addresses/`）の条件が無く漏れる** |
| 監査: VPC・サブネット・FW ルール | 20 | 6 | **18** | 0 | 修正案は **VPC（`/networks/`）の条件が無く漏れる** |
| 監査: Scheduler ジョブ（h） | 31 | **0** | 31 | 0 | 現行に条件が無い |
| 監査: Certificate Manager | 4 | **0** | 4 | 0 | 現行に条件が無い（C3） |
| 監査: CAS（Admin Activity） | 6 | **0** | 6 | 0 | 現行に条件が無い（C3） |
| Data Access: CAS の証明書発行 | 1 | **0** | 1 | 0 | 現行に条件が無い |
| 監査: IAM・SA・プロジェクト（共通） | 16 | 0 | 0 | 0 | どちらも入れない（プロジェクト共通として `_Required` 扱い。整理資料 6章どおり） |
| 全ログ | 1421 | 983 | 1171 | 7 | |

修正案（7.1）で入らなかったログの内訳（上位）:

| logName | resource.type | 件数 | 扱い |
|---|---|---|---|
| `GCEGuestAgent` / `GCEGuestAgentManager` / `diagnostic-log` / `google_metadata_script_runner` / `OSConfigAgent` など | `gce_instance` | 約 200 | VM のゲスト側のログ。ラベルに **インスタンス名が無い**（`instance_id` と `zone` だけ）ので、名前では振り分けられない |
| `compute.googleapis.com/vm_extension_policies`、`shielded_vm_integrity` | `gce_instance` | 47 | 同上 |
| IAM・Resource Manager の監査ログ | `audited_resource` / `service_account` / `project` | 16 | プロジェクト共通 |
| Scheduler の `CreateJob`（1 件目） | `audited_resource` | 7 | 下の 3 章 |

### 2.2 地域で h / d を振り分ける場合（東京＝h、大阪＝d の前提）

ラベル名の違いを吸収した条件（h 用。d は `asia-northeast2` に置き換える）:

```
resource.labels.location=~"^asia-northeast1"      -- リージョン値・ゾーン値の両方
OR resource.labels.region="asia-northeast1"        -- 内部 ALB のリクエストログ
OR resource.labels.zone=~"^asia-northeast1-"       -- VM・ディスクの監査ログ
OR protoPayload.resourceName:("/locations/asia-northeast1" OR "/regions/asia-northeast1/" OR "/zones/asia-northeast1-")
                                                    -- audited_resource 型（Scheduler・Certificate Manager・CAS）
```

16:20:50〜16:31:00 のログに当てた結果（件数）:

| 分類 | 全件 | ラベルだけ（上 3 行）h | 上＋resourceName h | 同 d |
|---|---|---|---|---|
| LB リクエスト | 84 | 84 | 84 | 0 |
| ヘルスチェック | 10 | 10 | 10 | 0 |
| VPC Flow Logs / Firewall ログ | 490 / 442 | 全件 | 全件 | 0 |
| Scheduler 実行 h / d | 10 / 2 | 10 / 0 | 10 / 0 | 0 / 2 |
| 監査: VM / ディスク / IG / LB 部品 | 20 / 2 / 6 / 16 | 全件 | 全件 | 0 |
| VM のゲスト側のログ（`gce_instance`） | 235 | 235 | 235 | 0 |
| 監査: Scheduler ジョブ h / d | 31 / 5 | 0 / 0 | 31 / 0 | 0 / 5 |
| 監査: Certificate Manager / CAS / CAS 発行 | 4 / 6 / 1 | 0 | 全件 | 0 |
| 監査: VPC・サブネット・FW ルール | 20 | 6 | 6 | 0 |
| 監査: IAM・Resource Manager（共通） | 16 | 0 | 0 | 0 |
| 全ログ | 1428 | | 1371 | 7 |

- **ラベルだけ** で、ラベルを持つログ（LB・ヘルスチェック・Flow Logs・FW ログ・Scheduler 実行・GCE の監査・VM のゲスト側のログ）はすべて h / d に分かれた。名前ベースの修正案では拾えなかった VM のゲスト側のログも入る。
- `audited_resource` 型（Scheduler・Certificate Manager・CAS の監査ログ）は地域ラベルが無いので、`protoPayload.resourceName` の地域で補う必要がある。
- 地域では分けられないもの: **グローバルなリソース**（VPC・ファイアウォールルールの監査ログ。14 件）と **プロジェクト共通**（IAM など）。VPC・FW ルールを環境に振り分けたいなら名前の条件（`/networks/demo-h-`、`/firewalls/demo-h-`）を足す。
- 表の計測では `"/locations/asia-northeast1/"`（末尾 `/` あり）で当てたため、Scheduler の `CreateJob` の 1 件目（`resourceName` が `.../locations/asia-northeast1` で終わる。8 件）が漏れた。上の条件は末尾の `/` を外してある（`asia-northeast1` で始まる別リージョンは現状無い）【末尾なし版は未計測】。
- 名前ベース（7.1）と比べた違い: 地域ベースは **同じプロジェクトの東京にある他システムのリソースも入る**（C2）。システムを分けたいなら名前の条件と AND する。

---

## 3. 想定と違ったこと・新しく分かったこと

| # | 内容 | 理由・影響 |
|---|---|---|
| 1 | **Scheduler で VM を停止しても、ヘルスチェックの UNHEALTHY 遷移ログは出ない** | 停止した VM はヘルスチェックの対象から外れる（過去の検証 `monitoring/vm-alb-scheduler` と同じ）。2 台とも停止すると LB は **503 を 30 件**返した。遷移ログを出すには「VM は動いているが応答しない」状態が要る → ヘルスチェック許可のファイアウォールを 40 秒無効にして、`HEALTHY→UNHEALTHY(TIMEOUT)` を 2 件出した（16:28:39 / 16:28:41） |
| 2 | **Scheduler の `CreateJob` は 1 回の作成で監査ログが 2 件出る**。1 件目は `resourceName` が親（`projects/<PJ>/locations/asia-northeast1`）でジョブ名が無い | 2 件目には `.../jobs/<名前>` が入るので、名前の条件でも作成は拾える。ジョブ名は `protoPayload.request.job.name` にも入る |
| 3 | **現行フィルタの `location="asia-northeast1"` は、リージョンにある部品の監査ログ（LB 部品・サブネット・アドレス）を拾っていた** | 監査ログの resource（`gce_backend_service` など）は `location` ラベルを持つ。東京＝h なので h の振り分けとしては正しいが、**地域を表すラベル名がリソースタイプで違う**（`location` / `region` / `zone`、`location` にゾーン値が入るものもある）ため、`location` の完全一致だけでは LB・ヘルスチェック・VM などが漏れる。2.2 の条件にすれば拾える。なお同じプロジェクトの東京にある **他システム** のリソースも入る点は残る（C2） |
| 4 | 修正案（7.1）には **`/targetHttpProxies/`、`/addresses/`、`/networks/` が無い** | 修正案に追加する |
| 5 | VM のゲスト側のログ（ゲストエージェント、起動スクリプトなど）は、どちらのフィルタにも入らない | ラベルにインスタンス名が無い。`_Default` に残る（調査用 30 日で足りる想定） |
| 6 | d（大阪）の Scheduler は、名前（`^demo-d-`）でも地域（`asia-northeast2`）でも h から分けられた | 前提: **東京＝h、大阪＝d**（必ず一致する）。地域で分ける方法も成り立つ（2.2） |

---

## 4. シンクの書き込み用サービスエージェント（writer identity）

### 4.1 何か

シンクがログを宛先に書き込むときに使う ID。**宛先の種類によって要否が違う**（実際の値を `gcloud logging sinks describe <シンク名> --format='value(writerIdentity)'` で確認）。

| シンクの宛先 | 書き込み ID | 宛先側に必要な権限 |
|---|---|---|
| 同じプロジェクトのログバケット（`demo-h-log-bucket-sink` / `demo-d-log-bucket-sink`） | **なし**（空） | 不要（自動で書ける） |
| Pub/Sub（`demo-datadog-logs-sink`。Datadog 転送） | **`service-<プロジェクト番号>@gcp-sa-logging.iam.gserviceaccount.com`** | トピックに `roles/pubsub.publisher` |
| 別プロジェクトのログバケット・GCS・BigQuery | 同上（ドキュメントより。未検証） | バケットなら宛先プロジェクトで `roles/logging.bucketWriter`、GCS なら `roles/storage.objectCreator` など |

- この ID は **プロジェクトに 1 つの Logging のサービスエージェント**（Google 管理のサービスアカウント）。シンクごとには作られない（`unique_writer_identity = true` でも同じ値だった）。
- サービスエージェントには、プロジェクトに `roles/logging.serviceAgent` が付いている。

### 4.2 明示的に作る必要があるか

**この検証では必要だった。** Pub/Sub 宛てのシンクを Terraform で作ると、シンク自体は作られ、`writer_identity` にもサービスエージェントのアドレスが返ってきた。しかし、そのアドレスにトピックの権限を付ける段階で次のエラーになった。

```
Error 400: Service account service-<番号>@gcp-sa-logging.iam.gserviceaccount.com does not exist.
```

- 原因: Logging のサービスエージェントは、プロジェクトで最初に必要になったときに作られる（遅延作成）。このプロジェクトではまだ作られていなかった。シンクの作成 API はアドレスを返すが、その時点では実体が無い。
- 影響: Pub/Sub・GCS・別プロジェクト宛てのシンクを **新しいプロジェクトで Terraform から作るとき**、権限付与が失敗する可能性がある。同じプロジェクトのバケット宛てなら影響しない。
- 組織のドメイン制限（`iam.allowedPolicyMemberDomains`）があっても、サービスエージェントを作ったあとの Publisher 付与は **拒否されなかった**。

### 4.3 作成手順（実施したもの）

```sh
gcloud beta services identity create --service=logging.googleapis.com --project=<PJ>
#   → "Service identity created"
gcloud logging settings describe --project=<PJ>
#   → loggingServiceAccountId: service-<番号>@gcp-sa-logging.iam.gserviceaccount.com
```

- 上の 2 つを続けて実行し、そのあと（20 秒後）`terraform apply` をやり直したら成功した。1 つ目が「作成した」と返したので、作成したのは 1 つ目と判断している。2 つ目だけで作られるかは未確認。
- Terraform で事前に作るなら `google_project_service_identity`（`google-beta` provider、`service = "logging.googleapis.com"`）を使い、権限付与をそれに依存させる方法がある【未検証】。

---

## 5. まだ確かめていないこと

| 項目 | 状態 |
|---|---|
| Certificate Manager の有効期限ログ（`certificates_expiry`） | `demo-h-cert-02` が 19:20:58 に期限切れ。バックグラウンドで監視中 |
| SCC の Findings（`GCE_VULNERABILITY_ASSESSMENT`）と Pub/Sub 通知 | 16:33 時点で 0 件。監視中 |
| System Event（`guestTerminate`） | VM の中で shutdown する必要があり、SSH が要るので未実施 |
| ログをシンクで実際にバケット・Pub/Sub に振り分ける | 次の段階 |
