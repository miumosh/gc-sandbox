# log_sink: ログを特定のログバケットに集約する（調査メモ）

Log Router のシンクで、次の 2 種類のログを専用のログバケットに集約するための **包含フィルタ** と **ベストプラクティス** を、一次情報（Google Cloud 公式ドキュメント）をもとに整理した。

1. [`../../monitoring/vm-alb-scheduler`](../../monitoring/vm-alb-scheduler) で検討した監視用のログ（ALB・ヘルスチェック・Scheduler・Compute の監査ログなど）→ **東京・大阪でバケットを分ける**
2. Security Command Center（SCC）の管理操作の監査ログと、IAM の監査ログ → **東京に寄せる**（理由は 3.1）

> 注意: この資料は **ドキュメントレベルの整理** で、まだ何も apply していない。フィルタは Logs Explorer で実データに当てて確認してから使う。
>
> 出典の書き方:
> - **[D]** 公式ドキュメントで本文を確認した
> - **[D*]** 公式ドキュメントだが、ページが長く、取得時に要約された部分から得た（原文での再確認が必要）
> - **[V]** このリポジトリの検証（vm-alb-scheduler）で実ログから確認した
> - **[要確認]** 一次情報で確認しきれていない

---

## 0. 結論（要約）

| 項目 | 結論 |
|---|---|
| バケットの構成 | ログ集約用プロジェクトに、`asia-northeast1`（東京）と `asia-northeast2`（大阪）のログバケットを作る。どちらの地域もログバケットに対応している [D] |
| 東京・大阪の分け方 | シンクは地域を判定できないので、**フィルタの中でリソースのラベル（`region`／`zone`／`location`）を見て分ける**。シンクを 2 本作り、大阪のシンクは「対象ログ AND 大阪の条件」、東京のシンクは「対象ログ AND NOT 大阪の条件」にする。こうすると、地域のラベルが無いログ（グローバルなリソース）は必ず東京に入り、どちらにも入らないログが出ない（2.2） |
| SCC・IAM の監査ログ | 東京に寄せる。SCC のデータ所在地の選択肢は `eu`／`sa`／`us` だけで日本は無く [D]、IAM・Resource Manager の監査ログのリソース型には地域のラベルが無い [D] |
| SCC・IAM のシンクを作る場所 | **組織レベルの集約シンク（`includeChildren=true`、非インターセプト）**。組織・フォルダの IAM ポリシー変更の監査ログは組織・フォルダ自体に書かれるので、プロジェクトのシンクでは拾えない [D] |
| 注意すべき点 | SCC の「検出結果のミュート・状態変更・通知設定の変更」は **データアクセス監査ログ（DATA_WRITE）** で、デフォルトでは記録されない [D]。STS のトークン交換や、サービスアカウントの短期認証情報の発行も同様（ADMIN_READ）[D] |
| `_Required`／`_Default` とアラート | ログはどちらか一方に自動で振り分けられ、利用者は選ばない。ログベースのアラートはシンク・バケットを指定せず、**どれかのバケットに保存されたログ** を評価する [D]（5 章） |
| ログ監視の元バケット | 公式のベストプラクティスは見つからなかった。**運用の監視は各ワークロードのプロジェクト（自分の `_Required`／`_Default`）、セキュリティ監査の監視は集約用プロジェクトのバケット** を推奨する（6 章） |

---

## 1. 前提: Log Router・シンク・ログバケットの仕様

### 1.1 シンク

| 項目 | 内容 | 出典 |
|---|---|---|
| 別プロジェクトのバケットへの転送 | できる。"The destination of a sink can be in a different resource from the sink." | [D] routing/overview |
| 書き込み権限 | 同じプロジェクトのバケットなら自動で許可される（writerIdentity は無し）。別プロジェクトなら、シンクの書き込み ID（サービスアカウント）に、**宛先プロジェクトで** `roles/logging.bucketWriter`（Logs Bucket Writer）を付ける | [D] configure_export_v2 |
| 同じログを複数のシンクで転送 | できる。各シンクが独立してフィルタを評価する（"multiple log sinks can route the same log entry"）。→ `_Required` に入る管理アクティビティ・システムイベントの監査ログも、ユーザーのシンクで別のバケットに **コピー** できる | [D] routing/overview |
| `_Required` シンク | 変更・削除・無効化はできない。`_Required` バケットの保持期間は 400 日固定で変えられない | [D] routing/overview, buckets |
| 宛先プロジェクト側の注意 | 別プロジェクトの `_Required` 相当のログを受け取った宛先プロジェクトでは、`_Default`／`_Required` シンクがそれらを除外する（宛先プロジェクトの `_Default` に二重には入らない） | [D] routing/overview |
| 上限 | シンクは 1 プロジェクト 200 個（引き上げ可）、集約シンクは 1 組織・フォルダ 200 個。**包含フィルタは 20,000 文字まで**。除外フィルタはシンクごとに 50 個まで（引き上げ不可） | [D] quotas |
| 地域を限定したエンドポイント | シンクはグローバルのエンドポイントを使う。地域エンドポイント（REP）は非対応 | [D] configure_export_v2 |

### 1.2 集約シンク（組織・フォルダのシンク）

| 種類 | 動き | 子リソースの `_Required`／`_Default` |
|---|---|---|
| 非インターセプト（`includeChildren=true`） | 一致したログを宛先に送る。子リソース側のシンクにも通常どおり流れる | 影響なし（子のプロジェクトにもコピーが残る） |
| インターセプト（`interceptChildren=true`） | 一致したログは子リソースのシンクに送られない | **`_Required` だけは例外で必ず送られる**（"the log entry is always sent to the `_Required` log sink"）。`_Default` には入らなくなる |

- 集約シンクの宛先にログバケット（`logging.googleapis.com/projects/<集約用プロジェクト>/locations/<地域>/buckets/<バケット>`）を指定できる [D] aggregated_sinks
- 公式の推奨（central-log-storage）: **組織レベルの非インターセプト集約シンク**で、中央のプロジェクトのログバケットに集める。"A non-intercepting aggregated sink lets you route log entries from across your Google Cloud organization to a central location while allowing child resources to route and store their own copies of those logs." [D]
- インターセプトは「子リソースで参照・転送できるログを制御したい場合」に使う [D]。今回の目的（集約・保管）では非インターセプトでよい

### 1.3 ログバケット

| 項目 | 内容 | 出典 |
|---|---|---|
| 地域 | `asia-northeast1`（Tokyo）、`asia-northeast2`（Osaka）とも対応 | [D] region-support |
| 地域の変更 | **作成後は変えられない**。移すときは新しいバケットを作り、シンクの宛先を変えてから古いバケットを消す | [D] buckets |
| グローバル・マルチリージョン | `global` や `us`／`eu` のバケットは、単一リージョンのバケットより耐障害性が高いわけではない | [D] region-support |
| 保持期間 | 1〜3,650 日（デフォルト 30 日）。短くした場合は 7 日の猶予がある | [D] buckets |
| バケットのロック | `--locked` で保持ポリシーを固定し、削除もできなくする。**元に戻せない**（"Locking a log bucket is irreversible."）。コンソールからはロックできない | [D] buckets |
| CMEK | 作成時に指定する。**作成後に暗号鍵の管理方法は変えられない** | [D] buckets |
| Log Analytics | アップグレードは元に戻せない。プロジェクトレベルのバケットだけ。ロックしたバケットは対象外（`_Required` を除く）。他の設定変更と同時に行わない | [D] buckets |
| ログビュー | バケットの一部のログだけを読ませる。`roles/logging.viewAccessor`（IAM 条件付き）で付与。1 バケット 30 個まで | [D] buckets, quotas |
| 取り込みの上限 | 地域ごと・プロジェクトごとに上限がある（主要な地域 4.8 GB/分） | [D] quotas |

### 1.4 組織のデフォルト設定

- `gcloud logging settings update --organization=<ORG_ID> --storage-location=asia-northeast1` で、**今後作られる** プロジェクトの `_Default`／`_Required` バケットの作成場所を東京にできる。既存のバケットは移らない [D] default-settings
- 組織のポリシー `gcp.resourceLocations` で、その地域が許可されている必要がある [D]
- `--disable-default-sink` で、新しいプロジェクトの `_Default` シンクを無効にできる（今回は不要）[D]

### 1.5 地域で分けるときの限界（重要）

- シンクには「地域」という設定が無い。**どのバケットに入るかは、フィルタの条件だけで決まる**
- 公式ドキュメントには、Log Router がどの地域でログを処理するか（転送中のデータがどこを通るか）の記載が無い [D] routing/overview（Log Router はバッファのため一時的にログを保持する、とだけある）
- したがって、この構成で保証できるのは「**保存先のバケットの地域**」まで。「大阪のログが転送中も大阪から出ない」ことは、ドキュメントからは保証できない

### 1.6 料金 [要確認]

- 料金ページ（`cloud.google.com/products/observability/pricing`）は本文を取得できず、単価・無料枠・「`_Required` に入るログを別バケットにコピーした場合の課金」を一次情報で確認できていない
- 確認できたこと: 課金項目に「保持（無料の保持期間を超えてバケットに保存したログの量）」があり、指標として "Log bucket bytes ingested" などがある [D] estimating-bills
- 監査ログの種類ごとの扱い: 管理アクティビティ・システムイベントは「課金対象外」、データアクセス・ポリシー拒否は「課金対象」[D] audit/best-practices。ただしこれは `_Required`／`_Default` に入る場合の話で、ユーザーのバケットにコピーしたときの扱いは料金ページで確認する
- **apply の前に、Cloud Billing Catalog API の SKU（Cloud Logging）で単価と課金単位を確認する**

---

## 2. vm-alb-scheduler のログを東京・大阪のバケットに集約する

### 2.1 対象のログ

[`monitor-required.md`](../../monitoring/vm-alb-scheduler/monitor-required.md) の 7 章と [`monitor-additional.md`](../../monitoring/vm-alb-scheduler/monitor-additional.md) の 6 章で、Datadog への転送用に決めたフィルタをそのまま使う（ログバケットへの集約でも対象は同じ）。

| # | ログ | logName / resource.type | 地域のラベル | 地域の値の例 | 出典 |
|---|---|---|---|---|---|
| L1 | 内部 ALB のリクエストログ（5xx） | `loadbalancing.googleapis.com%2Frequests` / `internal_http_lb_rule` | `resource.labels.region` | `asia-northeast1` | [D] l7-internal/monitoring, [V] |
| L2 | ヘルスチェックログ | `compute.googleapis.com%2Fhealthchecks` / `gce_instance_group` | `resource.labels.location` | `asia-northeast1-a`（ゾーン） | [D] resource-list（"Compute Engine zone containing the instance group."）, [V] |
| L3 | Cloud Scheduler の実行ログ | `cloudscheduler.googleapis.com%2Fexecutions` / `cloud_scheduler_job` | `resource.labels.location` | `asia-northeast1`（"The region of the job."） | [D] resource-list, logName は [V] |
| L4 | Compute の監査ログ（start／stop／delete／insert／reset／setMachineType） | `cloudaudit.googleapis.com%2Factivity` / `gce_instance` | `resource.labels.zone` | `asia-northeast1-a` | [D] resource-list, [V] |
| L5 | Compute のシステムイベント監査ログ（hostError など） | `cloudaudit.googleapis.com%2Fsystem_event` / `gce_instance` | `resource.labels.zone` | 同上 | [D] |
| L6 | Certificate Manager の期限ログ | `certificatemanager.googleapis.com%2Fcertificates_expiry` / `certificatemanager.googleapis.com/Project` | `resource.labels.location` | `asia-northeast1` または `global` | [D] resource-list（"GCP location."） |
| L7 | Backup and DR のジョブログ | `backupdr.googleapis.com%2Fbdr_backup_plan_jobs` など / `backupdr.googleapis.com/BackupDRProject` | `resource.labels.location` | `asia-northeast1` | [D] resource-list（"The GCP location."） |
| L8 | Certificate Manager／Backup and DR／Oracle の管理アクティビティ監査ログ | `cloudaudit.googleapis.com%2Factivity` / [要確認] | [要確認] | – | – |

補足:
- **L1 の logName**: 公式ドキュメントの表は `projects/PROJECT_ID/logs/requests` と書いているが、検証の実ログは `loadbalancing.googleapis.com%2Frequests` だった [V]。実ログに合わせる
- **L1 のクロスリージョン内部 ALB** も、同じ `internal_http_lb_rule` で記録される（"The logging and monitoring metrics for both regional internal Application Load Balancers and cross-region internal Application Load Balancers are the same."）[D]。クロスリージョンの場合の `region` の値（転送ルールの地域か）は [要確認]
- **L2 のリージョン MIG**: `location` の説明は「ゾーン」だが、リージョン MIG の場合に地域名（`asia-northeast2`）になるかは [要確認]。下のフィルタはどちらでも一致する書き方にしている
- **L3**: Scheduler の公式ページ（viewing-logs）は監査ログ（`resource.type="audited_resource"`）のフィルタしか載せておらず、実行ログの logName は検証で確認した値 [V]
- **L6**: Google マネージド証明書をグローバルの ALB で使う場合は `location="global"` になる想定。下の分け方では東京に入る
- **L8**: 監査ログの `resource.type` と地域のラベルはサービスごとに違い、確認できていない。地域のラベルが無ければ東京に入る

### 2.2 東京・大阪の分け方（考え方）

```
大阪のシンク: (対象ログ) AND (大阪の条件)
東京のシンク: (対象ログ) AND NOT (大阪の条件)
```

- 公式ドキュメントの仕様: "When you use the Boolean NOT operator on a missing field, the result is TRUE"、また "all comparisons using missing fields fail silently"（ペイロードとラベルの項目）[D] logging-query-language
- よって、**地域のラベルが無いログ（`global` のリソース、監査ログの `audited_resource` など）は「大阪の条件」が偽になり、東京のシンクに入る**。どちらのシンクにも入らないログ、両方に入るログが出ない
- 逆に「東京の条件」を明示して `東京 = (対象) AND (東京の条件)` とすると、ラベルの無いログがどちらにも入らなくなるので、この形にはしない
- 正規表現は RE2 で、大文字小文字を区別し、アンカーは付かない（"Queries are case sensitive and aren't anchored by default."）[D]。`^`・`$` を明示する

大阪の条件:

```
(
  resource.labels.region="asia-northeast2"
  OR resource.labels.zone=~"^asia-northeast2-[a-z]$"
  OR resource.labels.location=~"^asia-northeast2(-[a-z])?$"
)
```

| ラベル | 対象 |
|---|---|
| `region` | L1（内部 ALB） |
| `zone` | L4・L5（`gce_instance`） |
| `location` | L2（ゾーン値）、L3・L6・L7（リージョン値）。ゾーン・リージョンのどちらでも一致させる |

### 2.3 包含フィルタ（プロジェクトのシンク）

対象ログ（`<PROJECT_ID>` はログを出すプロジェクト。監視側の条件と同じく、ALB は 5xx だけに絞っている）:

```
(
  (logName="projects/<PROJECT_ID>/logs/loadbalancing.googleapis.com%2Frequests"
    AND resource.type="internal_http_lb_rule"
    AND httpRequest.status>=500)
  OR
  (logName="projects/<PROJECT_ID>/logs/compute.googleapis.com%2Fhealthchecks"
    AND resource.type="gce_instance_group")
  OR
  (logName="projects/<PROJECT_ID>/logs/cloudscheduler.googleapis.com%2Fexecutions"
    AND resource.type="cloud_scheduler_job")
  OR
  (logName="projects/<PROJECT_ID>/logs/cloudaudit.googleapis.com%2Factivity"
    AND resource.type="gce_instance"
    AND protoPayload.methodName=~"compute\.instances\.(start|stop|delete|insert|reset|setMachineType)$")
  OR
  (logName="projects/<PROJECT_ID>/logs/cloudaudit.googleapis.com%2Fsystem_event"
    AND resource.type="gce_instance")
  OR
  (logName="projects/<PROJECT_ID>/logs/certificatemanager.googleapis.com%2Fcertificates_expiry")
  OR
  (logName:"logs/backupdr.googleapis.com%2Fbdr_backup_plan")
  OR
  (logName="projects/<PROJECT_ID>/logs/cloudaudit.googleapis.com%2Factivity"
    AND protoPayload.serviceName=("certificatemanager.googleapis.com" OR "backupdr.googleapis.com" OR "oracledatabase.googleapis.com"))
)
```

**大阪のシンク**（宛先: `logging.googleapis.com/projects/<集約用プロジェクト>/locations/asia-northeast2/buckets/<大阪のバケット>`）

```
<対象ログ>
AND
(
  resource.labels.region="asia-northeast2"
  OR resource.labels.zone=~"^asia-northeast2-[a-z]$"
  OR resource.labels.location=~"^asia-northeast2(-[a-z])?$"
)
```

**東京のシンク**（宛先: `.../locations/asia-northeast1/buckets/<東京のバケット>`）

```
<対象ログ>
AND NOT
(
  resource.labels.region="asia-northeast2"
  OR resource.labels.zone=~"^asia-northeast2-[a-z]$"
  OR resource.labels.location=~"^asia-northeast2(-[a-z])?$"
)
```

補足:
- ALB のリクエストログを **すべて** 保管したい場合は、L1 の `httpRequest.status>=500` を外す（検証の 2 秒ごとのリクエストで約 1,300 件／時。量と料金に注意）
- L1 の logName を入れているのは、Cloud Monitoring のアラートのイベントログも同じ `resource.type="internal_http_lb_rule"` で記録されるため [V]（[KNOWLEDGE.md](../../monitoring/vm-alb-scheduler/KNOWLEDGE.md) 1.2）
- ここでは監査ログの `_Required` のコピーも含む。`_Required` には各プロジェクトで 400 日残っているので、集約バケットは「1 か所で見る」「保持を延ばす・ロックする」目的になる
- 複数のプロジェクトをまとめる場合は、プロジェクトごとにシンクを作るか、フォルダ・組織の集約シンクにして `logName="projects/<PROJECT_ID>/..."` を `logName:"/logs/compute.googleapis.com%2Fhealthchecks"` のように書き換える（`:` は部分一致 [D]。ただし完全一致より遅い）
- 文字数: このフィルタは約 1,500 文字で、上限（20,000 文字）に余裕がある

### 2.4 確認方法（導入時）

1. Logs Explorer で「大阪の条件」と「NOT 大阪の条件」をそれぞれ対象ログに付けて実行し、件数の合計が対象ログの件数と一致することを確認する
2. 東京側の結果に `asia-northeast2` を含むログが無いことを確認する（`resource.labels` のキー名の違いによる漏れの確認）
3. L2（リージョン MIG を使う場合）、L1（クロスリージョン内部 ALB を使う場合）、L8 の `resource` を実ログで確認する

---

## 3. SCC の管理操作の監査ログと IAM の監査ログを集約する

### 3.1 東京に寄せる理由

| 理由 | 出典 |
|---|---|
| SCC のデータ所在地で選べるのは `eu`（EU）、`sa`（サウジアラビア）、`us`（米国）のマルチリージョンだけ。日本は無い。（"the Security Command Center API supports the following Google Cloud multi-regions as data locations"）また、データ所在地はプロジェクトレベルの有効化では使えない | [D] data-residency-support, activate-scc-overview |
| Resource Manager の監査ログは、すべて `resource.type="project"`（ラベルは `project_id` だけ） | [D] resource-manager/audit-logging, resource-list |
| IAM の監査ログのリソース型（`service_account`、`audited_resource` など）にも地域のラベルが無い | [D] iam/audit-logging/examples, resource-list |

→ 2.2 の考え方でも、これらはすべて「地域のラベルが無い」ので東京に入る。分けられないので、**最初から東京のバケット 1 つ** にする。

### 3.2 監査ログの基本 [D] logging/docs/audit

| 種類 | logName の末尾 | 記録 | 保存先（デフォルト） | 課金 |
|---|---|---|---|---|
| 管理アクティビティ | `cloudaudit.googleapis.com%2Factivity` | 常に記録。無効化・除外できない | `_Required` | 対象外 |
| データアクセス | `cloudaudit.googleapis.com%2Fdata_access` | **BigQuery 以外はデフォルトで無効** | `_Default` | 対象 |
| システムイベント | `cloudaudit.googleapis.com%2Fsystem_event` | 常に記録 | `_Required` | 対象外 |
| ポリシー拒否 | `cloudaudit.googleapis.com%2Fpolicy` | デフォルトで記録（除外は可） | `_Default` | 対象 |

- logName の先頭は `projects/<ID>`、`folders/<ID>`、`organizations/<ID>`、`billingAccounts/<ID>` のいずれか [D]
- 権限の種類と監査ログの種類の対応: **`ADMIN_WRITE` → 管理アクティビティ**、`ADMIN_READ`／`DATA_READ`／`DATA_WRITE` → データアクセス [D] iam/audit-logging

### 3.3 SCC の監査ログ

サービス名は 2 つ [D] logging/docs/audit/services:

- `securitycenter.googleapis.com`（Security Command Center API）
- `securitycentermanagement.googleapis.com`（Security Center Management API。カスタムモジュール、サービスの有効化設定など）

主なメソッドと監査ログの種類 [D] security-command-center/docs/audit-logging:

| 操作 | メソッド（例） | 権限の種類 | 監査ログ |
|---|---|---|---|
| 検出サービスの設定変更 | `google.cloud.securitycenter.settings.v1beta2.Settings.UpdateSecurityHealthAnalyticsSettings` など `Update*Settings` | ADMIN_WRITE | 管理アクティビティ |
| ミュートルールの作成・変更・削除 | `...SecurityCenter.CreateMuteConfig`／`UpdateMuteConfig`／`DeleteMuteConfig` | ADMIN_WRITE | 管理アクティビティ |
| 組織設定、BigQuery エクスポート、カスタムモジュール、ソースの IAM ポリシー | `UpdateOrganizationSettings`、`Create/Update/DeleteBigQueryExport`、`*CustomModule`、`SetIamPolicy` | ADMIN_WRITE | 管理アクティビティ |
| カスタムモジュール・サービスの作成・変更・削除（Management API） | `securitycentermanagement.googleapis.com` の Create／Update／Delete | ADMIN_WRITE | 管理アクティビティ |
| **検出結果の状態変更・ミュート** | `...SecurityCenter.SetFindingState`、`SetMute`、`v2...BulkMuteFindings` | **DATA_WRITE** | **データアクセス** |
| **通知設定（Pub/Sub 連携）の作成・変更** | `...SecurityCenter.CreateNotificationConfig`／`UpdateNotificationConfig` | **DATA_WRITE** | **データアクセス** |
| 検出結果・設定の参照 | `ListFindings`（DATA_READ）、`Get*Settings`・`ListMuteConfigs`（ADMIN_READ） | 読み取り | データアクセス |
| スキャンの実行（システム） | `DiskVulnerabilityScanStatus`、`VmThreatDetectionScanStarted` など | – | システムイベント（管理操作ではないので対象外） |

- 公式ドキュメントのフィルタ例: `protoPayload.serviceName="securitycenter.googleapis.com"`、`protoPayload.methodName="google.cloud.securitycenter.v1.SecurityCenter.SetMute"` など [D]
- **「誰が検出結果をミュートした・閉じた」「通知先を変えた」はデータアクセス監査ログでしか残らない**。管理操作として集約するなら、`securitycenter.googleapis.com` のデータアクセス監査ログの **DATA_WRITE だけ** を有効にする（DATA_READ の `ListFindings` はコンソールの閲覧でも大量に出る可能性があるので有効にしない）
- 「組織レベルとプロジェクトレベルのどちらで有効化したかで、一部の操作は監査ログに出たり出なかったりする」と記載がある [D]。**監査ログが組織とプロジェクトのどちらの logName に書かれるかは明記が無い [要確認]** → 組織レベルの集約シンク（`includeChildren=true`）にすれば、どちらに書かれても拾える
- 検出結果そのものはログではない。検出結果の保管は継続エクスポート（Pub/Sub）や BigQuery エクスポートで行う [D] data-residency-support（今回の対象外）

### 3.4 IAM の監査ログ

| 対象 | サービス名 | 主なメソッドと監査ログの種類 | 出典 |
|---|---|---|---|
| サービスアカウント・鍵・カスタムロール・Workload Identity プール・拒否ポリシー・PAB ポリシー | `iam.googleapis.com` | `google.iam.admin.v1.CreateServiceAccountKey`、`CreateRole`、`SetIAMPolicy`（SA の IAM ポリシー）、`google.iam.v1.WorkloadIdentityPools.CreateWorkloadIdentityPool`、`google.iam.v2.Policies.CreatePolicy`（拒否ポリシー）、`google.iam.v3.PrincipalAccessBoundaryPolicies.CreatePrincipalAccessBoundaryPolicy` → **管理アクティビティ**（ADMIN_WRITE）。`GetIAMPolicy`・`ListServiceAccountKeys` などは データアクセス（ADMIN_READ） | [D] iam/audit-logging |
| 組織・フォルダ・プロジェクトの IAM ポリシー | `cloudresourcemanager.googleapis.com` | `setIamPolicy`（organizations／folders／projects）→ 管理アクティビティ。**組織・フォルダの監査ログは組織・フォルダ自体に書かれる**（"contain the audit logs for the entity itself"）。リソース型は常に `project` | [D] resource-manager/audit-logging |
| その他のリソース（バケット、トピックなど）の IAM ポリシー | 各サービス | そのサービスが監査ログに対応していれば、`SetIamPolicy` が記録される | [D] iam/audit-logging/examples |
| 短期認証情報の発行（SA の借用） | `iamcredentials.googleapis.com` | `GenerateAccessToken` など → **データアクセス**。"To receive these audit logs, you must enable IAM audit logs for Data Access activity." | [D] examples-service-accounts |
| Workload Identity 連携のトークン交換 | `sts.googleapis.com` | `google.identity.sts.v1.SecurityTokenService.ExchangeToken` → **データアクセス**（ADMIN_READ）。IAM API と STS API の両方で「Admin Read」を有効にする必要がある | [D] audit-logging-sts, examples-workload-identity |

- methodName の表記はサービスで違う（プロジェクトの例は `SetIamPolicy`、SA は `google.iam.admin.v1.SetIAMPolicy`、Resource Manager の表は `cloudresourcemanager.v3.projects.setIamPolicy` 形式）[D]。大文字小文字を無視した後方一致で拾う
- ポリシーの差分は `protoPayload.serviceData.policyDelta.bindingDeltas`（`action`、`role`、`member`）に入る例がある [D] understanding-audit-logs（新しいサービスは `metadata` を使う場合がある）
- `SignBlob`・`SignJwt` は監査ログを出さないとされる [D*]

### 3.5 包含フィルタ（組織レベルの集約シンク、東京のバケット）

宛先: `logging.googleapis.com/projects/<集約用プロジェクト>/locations/asia-northeast1/buckets/<セキュリティ監査用バケット>`、`includeChildren=true`（非インターセプト）

**必須（管理アクティビティ。追加設定なしで記録される）**

```
logName:"cloudaudit.googleapis.com%2Factivity"
AND
(
  protoPayload.serviceName=("securitycenter.googleapis.com" OR "securitycentermanagement.googleapis.com" OR "iam.googleapis.com")
  OR protoPayload.methodName=~"(?i)setiampolicy$"
)
```

| 条件 | 拾うもの |
|---|---|
| `serviceName=securitycenter／securitycentermanagement` | SCC の設定・ミュートルール・カスタムモジュールなどの管理操作 |
| `serviceName=iam.googleapis.com` | SA・鍵・ロール・Workload Identity・拒否ポリシー・PAB の変更 |
| `methodName=~"(?i)setiampolicy$"` | 組織・フォルダ・プロジェクト・各リソースの IAM ポリシー変更（サービスを問わず） |

**任意（データアクセス。事前に監査ログの設定を有効にする必要がある）**

```
OR
(
  logName:"cloudaudit.googleapis.com%2Fdata_access"
  AND
  (
    (protoPayload.serviceName="securitycenter.googleapis.com"
      AND protoPayload.authorizationInfo.permissionType="DATA_WRITE")
    OR protoPayload.serviceName=("iamcredentials.googleapis.com" OR "sts.googleapis.com")
  )
)
```

| 条件 | 拾うもの | 必要な監査ログ設定（組織の `auditConfigs`） |
|---|---|---|
| SCC の DATA_WRITE | 検出結果のミュート・状態変更、通知設定の変更 | `securitycenter.googleapis.com` で `DATA_WRITE` |
| `iamcredentials` | SA の借用（アクセストークンの発行など） | `iamcredentials.googleapis.com` で `DATA_READ`／`DATA_WRITE`（種類は [要確認]） |
| `sts` | Workload Identity 連携のトークン交換 | `iam.googleapis.com` と `sts.googleapis.com` で `ADMIN_READ` |

補足:
- `(?i)` は RE2 の大文字小文字を無視する指定。Logging は RE2 を使う [D] が、この書き方の動作は実ログで確認する [要確認]
- `protoPayload.authorizationInfo.permissionType` は監査ログの例に出てくる項目 [D] examples（`"permissionType": "ADMIN_WRITE"`）。`authorizationInfo` は配列なので、SCC のデータアクセスログでこの条件が効くかを実ログで確認する [要確認]。効かない場合は methodName で `SetFindingState|SetMute|BulkMuteFindings|CreateNotificationConfig|UpdateNotificationConfig|DeleteNotificationConfig` を列挙する
- データアクセス監査ログの設定は組織 → フォルダ → プロジェクトに継承され、**親で有効にしたものは子で無効にできない** [D] configure-data-access。組織で有効にすると全プロジェクトの `_Default` に入って課金されるので、有効にするサービスと種類は最小限にする
- `auditConfigs` を `gcloud ... set-iam-policy` で変更するときは、`bindings` と `etag` を消さないこと（アクセスを失う）[D] configure-data-access
- ポリシー拒否ログ（VPC Service Controls など）も監査対象にするなら `logName:"cloudaudit.googleapis.com%2Fpolicy"` を追加する（今回の範囲外）

---

## 4. ベストプラクティス（一次情報にあるもの）

| # | 内容 | 出典 |
|---|---|---|
| B1 | **組織レベルの非インターセプト集約シンク** で、ログ集約用プロジェクトのログバケットに集める。子プロジェクトにも自分のコピーが残る | [D] central-log-storage |
| B2 | ログ集約用プロジェクトに **lien（削除防止）** を付ける | [D] routing/overview |
| B3 | 保持期間を決める（1〜3,650 日）。改ざん・削除を防ぐなら **バケットをロック** する。ロックは取り消せないので、保持期間を決めてから行う | [D] audit/best-practices, buckets |
| B4 | **CMEK** で暗号化する（作成時にしか指定できない） | [D] audit/best-practices, buckets |
| B5 | **ログビュー** で読める範囲を絞り、`roles/logging.viewAccessor` で最小権限を付ける。必要なら項目単位のアクセス制御（Observability Analytics で分析するバケットには使わない） | [D] audit/best-practices, buckets |
| B6 | データアクセス監査ログは、必要なサービス・種類だけ有効にする（費用に注意。開発用プロジェクトでは除外を検討） | [D] audit/best-practices |
| B7 | ログバケットはリージョンのリソース。保存場所の要件に合わせて地域を選ぶ（作成後は変えられない） | [D] audit/best-practices, buckets |
| B8 | 組織のデフォルト設定で、新しいプロジェクトの `_Default`／`_Required` を東京に作る | [D] default-settings |
| B9 | 監査ログにはログベースのアラートを設定する | [D] audit/best-practices |
| B10 | 監査人に渡す場合は、Cloud Storage にコピーする（元のログはバケットに残る） | [D] audit/best-practices |

このリポジトリでの適用案:

| 項目 | 案 |
|---|---|
| プロジェクト | ログ集約用プロジェクトを 1 つ（lien 付き） |
| バケット | `ops-logs-tokyo`（asia-northeast1）、`ops-logs-osaka`（asia-northeast2）、`sec-audit-tokyo`（asia-northeast1） |
| 保持期間 | 運用ログ: 要件に合わせる（例: 400 日）。セキュリティ監査: 要件に合わせて長め（例: 1〜7 年）＋ ロック |
| シンク | 運用ログ: 対象プロジェクトに 2 本（東京・大阪）。セキュリティ監査: 組織に 1 本（`includeChildren=true`） |
| 権限 | シンクの書き込み ID に、集約用プロジェクトで `roles/logging.bucketWriter` |

---

## 5. `_Required`／`_Default` シンクとログアラートの関係

### 5.1 `_Required` と `_Default`

プロジェクト・請求先アカウント・フォルダ・組織のそれぞれに、Cloud Logging が自動で作るシンク。宛先は同じリソースにある同名のバケット [D] routing/overview（"For each Google Cloud project, billing account, folder, and organization, Cloud Logging creates two log sinks, one named _Required and the other named _Default."）。

| | `_Required` | `_Default` |
|---|---|---|
| 包含フィルタ | 管理アクティビティ・システムイベント・アクセスの透明性の監査ログ（`cloudaudit` と `externalaudit` の `LOG_ID`） | 空（すべてのログに一致） |
| 除外フィルタ | なし | `_Required` と同じ監査ログを `NOT LOG_ID(...)` で除外 |
| 対象 | そのリソースで発生したログだけ | すべて（他から転送されてきたログを含む） |
| vm-alb-scheduler での例 | `compute.instances.start/stop` などの監査ログ、`hostError` などのシステムイベント | ヘルスチェック、ALB のリクエスト、Scheduler の実行ログ、データアクセス監査ログ、ポリシー拒否ログ |
| 保持 | 400 日固定。変更不可 [D] quotas | デフォルト 30 日。1〜3,650 日に変更可 [D] buckets |
| 変更 | シンク・バケットとも変更・削除・無効化できない | フィルタ・除外の変更、無効化ができる |

- **使い分けは利用者が決めるものではない**。フィルタが排他なので、同じログが両方に入ることはない。利用者が手を入れられるのは `_Default` だけ（不要なログの除外、保持期間の延長など）
- フォルダ・組織にはユーザー定義のバケットを作れない（"You can't create user-defined log buckets in folders or organizations."）。フォルダ・組織のバケットの保持期間も延ばせない [D] routing/overview

### 5.2 ログベースのアラートが評価するログ

ログベースのアラート（`condition_matched_log`）には、読み込むシンクやバケットを指定する項目が無い。公式ドキュメントの仕様は次のとおり [D] alerting/log-based-alerts, alerting/monitoring-logs。

| 仕様 | 原文 |
|---|---|
| ログがどこかのバケットに **保存されたとき** に評価する。保存されないログは対象外 | "You can't use log-based alerting policies to monitor log entries that aren't stored in log buckets." |
| 除外したログは対象外 | "Log-based alerting policies don't operate on excluded logs." |
| 対象のプロジェクト: ログが発生したプロジェクトと、ログが転送された先のプロジェクト | プロジェクト X で発生し、プロジェクト Y のバケットに転送されたログは、"defined in project X and in project Y" のポリシーが評価する |
| 組織・フォルダ・請求先アカウントで発生したログは監視できない | "You can't use log-based alerting policies to monitor log entries that originate in folders, billing accounts, or organizations." |
| Logs Explorer のスコープ設定、Monitoring の指標スコープは関係しない | "Log-based alerting policies don't honor the scope setting in the Logs Explorer page." |
| インターセプトする集約シンクは、発生元プロジェクトのシンクでの転送を止めることがある | "these sinks might intercept a log entry and prevent it from being routed by the sinks in the project where the log entry originates." |

- つまり **「`_Required` と `_Default` のどちらから読むか」を選ぶ必要は無い**。どちらに入ってもアラートの対象になる
- 検証でも一致した [V]: `_Required` に入る監査ログのアラート（A7・S3）と、`_Default` に入るヘルスチェックのアラート（A1）が、同じプロジェクトでどちらも発報した（[RESULTS.md](../../monitoring/vm-alb-scheduler/RESULTS.md)）

### 5.3 ログベース指標の場合

| 種類 | 数えるログ | 出典 |
|---|---|---|
| プロジェクトスコープ（ユーザー定義） | そのプロジェクトのシンクを通るログ。除外したログも数える（"calculated from both included and excluded logs"） | [D] logs-based-metrics, routing/overview |
| バケットスコープ（ユーザー定義） | そのバケットに保存されるログ。発生元を問わない（"calculated from all logs destined for the bucket, regardless of where they originated"） | [D] logs-based-metrics |
| システム定義 | バケットに保存されたログだけ。除外したログは数えない | [D] logs-based-metrics |

- プロジェクトスコープの指標が「シンクを通るかどうか」に左右されるかは、2 つのページの書き方が食い違っている [要確認]

### 5.4 この構成での注意点

1. **監視しているログを `_Default` から除外しない**。除外して、どのバケットにも入らなくなると、そのログのアラートは鳴らなくなる（集約バケットに入っていれば鳴る）
2. **集約シンクは非インターセプトにする**。インターセプトにすると、発生元プロジェクトのシンクを通らなくなり（`_Required` は例外）、発生元のプロジェクトのアラートの前提が崩れる
3. **組織・フォルダで発生するログ（組織・フォルダの IAM ポリシー変更、組織レベルの SCC の操作など）は、ログベースのアラートで監視できない**。集約バケットのバケットスコープのログベース指標にアラートを掛けるか、Pub/Sub 経由で Datadog に送る（6.3）

---

## 6. ログ監視の元バケット（どこでアラートを評価するか）

### 6.1 公式のベストプラクティス

「アラートをどのプロジェクト・バケットのログで評価すべきか」を推奨する記載は、読んだ範囲の公式ドキュメントには **見つからなかった**。5.2 の仕様（発生元のプロジェクトでも、転送先のプロジェクトでも評価できる）があるだけ。以下は仕様と検証結果をもとにした検討。

### 6.2 選択肢の比較

| | A. 発生元のプロジェクト（各プロジェクトの `_Required`／`_Default`） | B. 集約用プロジェクトのバケット（`ops-logs-*`／`sec-audit-tokyo`） |
|---|---|---|
| アラートを置く場所 | 各ワークロードのプロジェクト | 集約用プロジェクト |
| 集約シンクへの依存 | **無い**。シンクのフィルタの誤り・変更・削除があってもアラートは鳴る | **有る**。シンクのフィルタから漏れたログ（ALB の 5xx 以外、東京・大阪の振り分けの漏れなど）は評価されない |
| 対象のログ | プロジェクトで発生したすべてのログ（`_Default` から除外しない限り） | シンクで絞ったログだけ |
| 組織・フォルダのログ | 監視できない | ログベースのアラートでは監視できない（バケットスコープの指標なら可能 [要確認]） |
| 管理の手間 | プロジェクトごとにポリシーを作る（Terraform のモジュールで吸収できる） | 1 か所でまとめて管理できる |
| 権限 | 運用チームがワークロードのプロジェクトで設定・参照する（現状どおり） | 運用チームに集約用プロジェクトの権限が必要。セキュリティ監査のバケットと同じプロジェクトになるので、権限の分離が難しくなる |
| 検証の実績 | **有る**（vm-alb-scheduler の A1〜A7・S1〜S3）[V] | 無い |
| 通知の重複 | 無い | A と併用すると、X と Y の両方のポリシーが同じログで発報する（5.2）。どちらか一方に決める |

### 6.3 推奨

| ログ | 監視の元 | 理由 |
|---|---|---|
| 運用のログ（2 章: ALB・ヘルスチェック・Scheduler・Compute の監査ログなど） | **A. 発生元のプロジェクト** | ・アラートを、保管用のシンクのフィルタ（5xx だけ、地域での振り分け）に依存させない。保管と監視の経路を分けておけば、片方の変更がもう片方を壊さない<br>・検証で動作を確認した構成そのまま<br>・`_Default` の保持期間（30 日）はアラートには関係ない（評価は保存した時点）。長期の保管は集約バケットが担う |
| セキュリティ監査のログ（3 章: SCC・IAM） | **B. 集約用プロジェクトの `sec-audit-tokyo`** | ・組織・フォルダで発生するログは A では監視できない（5.2）<br>・プロジェクトで発生する IAM の変更も含めて 1 か所で見られる<br>・セキュリティチームが集約用プロジェクトを管理し、運用チームと権限を分けられる |

B の実装方法（セキュリティ監査）:

| 対象 | 方法 |
|---|---|
| プロジェクトで発生するログ（プロジェクトの IAM 変更、SA の鍵の作成、プロジェクトレベルの SCC の操作） | 集約用プロジェクトにログベースのアラート（`condition_matched_log`）を置く。転送されてきたログも評価される [D] |
| 組織・フォルダで発生するログ（組織・フォルダの IAM 変更、組織レベルの SCC の操作） | `sec-audit-tokyo` に **バケットスコープのログベース指標** を作り、指標のアラートを掛ける。または Datadog の既存の取り込み（Pub/Sub）に追加して、Datadog のモニターで見る。どちらも未検証 [要確認] |

Datadog で監視する場合（[monitor-required.md](../../monitoring/vm-alb-scheduler/monitor-required.md) の 7 章）も同じ考え方で、Datadog 向けのシンクは保管用のシンクとは別に、発生元のプロジェクト（セキュリティ監査は組織）に置く。

---

## 7. 未確認の事項（導入前に確認すること）

| 項目 | 内容 |
|---|---|
| 組織・フォルダのログの監視 | バケットスコープのログベース指標が、組織から転送されたログを数えるか。ロックしたバケットに作れるか（6.3） |
| プロジェクトスコープの指標 | シンクを通らないログ（除外したログ）を数えるか。ドキュメントの記載が食い違っている（5.3） |
| 料金 | ユーザーのバケットに入れたときの取り込み単価・無料枠・保持の単価、`_Required` のログをコピーしたときの課金（1.6）。Cloud Billing Catalog API の SKU で確認する |
| 地域のラベル | リージョン MIG のヘルスチェックログの `location`、クロスリージョン内部 ALB の `region`、L8（各サービスの監査ログ）のリソース型 |
| SCC の監査ログの書き込み先 | 組織レベルで有効化した場合に、組織とプロジェクトのどちらの logName に書かれるか |
| フィルタの書き方 | `(?i)` の動作、`authorizationInfo.permissionType` の条件が配列に効くか |
| iamcredentials の権限の種類 | `GenerateAccessToken` などが DATA_READ と DATA_WRITE のどちらか |
| Log Router の処理場所 | 転送中のログがどの地域で処理されるか（ドキュメントに記載無し。1.5） |

---

## 参考（一次情報）

- Log Router の概要: https://docs.cloud.google.com/logging/docs/routing/overview
- シンクの作成（宛先の権限、上限）: https://docs.cloud.google.com/logging/docs/export/configure_export_v2
- 集約シンク: https://docs.cloud.google.com/logging/docs/export/aggregated_sinks
- ログの集中保管: https://docs.cloud.google.com/logging/docs/central-log-storage
- ログバケット: https://docs.cloud.google.com/logging/docs/buckets
- 対応リージョン: https://docs.cloud.google.com/logging/docs/region-support
- 組織のデフォルト設定: https://docs.cloud.google.com/logging/docs/default-settings
- 割り当てと上限: https://docs.cloud.google.com/logging/quotas
- ログベースのアラート: https://docs.cloud.google.com/logging/docs/alerting/log-based-alerts
- ログのモニタリング（アラートが評価するログ）: https://docs.cloud.google.com/logging/docs/alerting/monitoring-logs
- ログベース指標: https://docs.cloud.google.com/logging/docs/logs-based-metrics
- クエリ言語: https://docs.cloud.google.com/logging/docs/view/logging-query-language
- モニタリング対象リソースの一覧: https://docs.cloud.google.com/logging/docs/api/v2/resource-list
- 内部 ALB のログ: https://docs.cloud.google.com/load-balancing/docs/l7-internal/monitoring
- ヘルスチェックのログ: https://docs.cloud.google.com/load-balancing/docs/health-check-logging
- Cloud Scheduler のログ: https://docs.cloud.google.com/scheduler/docs/viewing-logs
- 料金の見積もり: https://docs.cloud.google.com/stackdriver/estimating-bills
- Cloud Audit Logs: https://docs.cloud.google.com/logging/docs/audit
- 監査ログのベストプラクティス: https://docs.cloud.google.com/logging/docs/audit/best-practices
- データアクセス監査ログの設定: https://docs.cloud.google.com/logging/docs/audit/configure-data-access
- 監査ログの読み方: https://docs.cloud.google.com/logging/docs/audit/understanding-audit-logs
- 監査ログに対応したサービス: https://docs.cloud.google.com/logging/docs/audit/services
- IAM の監査ログ: https://docs.cloud.google.com/iam/docs/audit-logging
- IAM の監査ログの例（SA）: https://docs.cloud.google.com/iam/docs/audit-logging/examples-service-accounts
- IAM の監査ログの例（Workload Identity）: https://docs.cloud.google.com/iam/docs/audit-logging/examples-workload-identity
- STS の監査ログ: https://docs.cloud.google.com/iam/docs/audit-logging/audit-logging-sts
- Resource Manager の監査ログ: https://docs.cloud.google.com/resource-manager/docs/audit-logging
- SCC の監査ログ: https://docs.cloud.google.com/security-command-center/docs/audit-logging
- Security Center Management API の監査ログ: https://docs.cloud.google.com/security-command-center/docs/reference/security-center-management/docs/audit-logging
- SCC のデータ所在地: https://docs.cloud.google.com/security-command-center/docs/data-residency-support
- SCC の有効化レベル: https://docs.cloud.google.com/security-command-center/docs/activate-scc-overview
- 検証で確認したログ: [../../monitoring/vm-alb-scheduler/KNOWLEDGE.md](../../monitoring/vm-alb-scheduler/KNOWLEDGE.md)、[monitor-required.md](../../monitoring/vm-alb-scheduler/monitor-required.md)、[logs/README.md](../../monitoring/vm-alb-scheduler/logs/README.md)
