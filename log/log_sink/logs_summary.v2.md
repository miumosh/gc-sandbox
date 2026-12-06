# ログ一覧・星取表・包含フィルタ まとめ v2

v1（`logs_summary.md`）からの変更点:

1. **要件追加**: 東京・大阪に分けられない **共通のログ（IAM、SCC など）は東京のカスタムバケット（h）に送る**。
2. **必要なログだけに絞る**: v1 の案 C（地域だけで振り分け）は、地域を持つログを全部取り込んでいた（VM のゲスト側のログなど資料に無いログも入る）。v2 では資料のログ一覧に載っている種類だけを取り込む。

- 検証環境: `./log-sources`（ログを出す・シンク）、`./scc-project`（SCC）。経緯は `log-sources/HISTORY.md`
- 前提: **東京（asia-northeast1）＝ h（本番）、大阪（asia-northeast2）＝ d（災対）**。同じプロジェクトに同居する
- 命名: `<sys>-<env>-<種別>-<連番>`（検証では `sys = demo`。ステークホルダーの名前を `demo-h-…` に読み替え）
- 記号: ○ = 入る・全件一致 / × = 入らない / － = 対象外 / 未 = 未検証

---

## 1. 方針（v2）

| 置き場所 | 入れるもの | 包含フィルタの考え方 |
|---|---|---|
| **h バケット（東京）** | 必要なログのうち、**大阪以外のもの全部**（東京のリソース ＋ 共通） | `必要 AND NOT 大阪` |
| **d バケット（大阪）** | 必要なログのうち、大阪のもの | `必要 AND 大阪` |
| Datadog（Pub/Sub、プロジェクトで 1 本） | アラート元と監査証跡（環境では分けない） | ログの種類で絞る（v1 と同じ） |
| `_Required` | Admin Activity・System Event（変更不可・400 日） | 既定 |
| `_Default` | 上以外（不要なログ、h / d に入れない Data Access） | 既定（任意で h・d と同じ条件を除外） |

- 「必要 AND NOT 大阪」にしたので、共通ログを列挙しなくても h に入る。h と d は重ならず、必要なログはどちらかに必ず入る（漏れ・二重が起きない）。
- 共通として h に入るもの（検証で確認）: IAM（SA 作成・`actAs`・プロジェクトの `SetIamPolicy`）、Resource Manager、SCC の設定変更・Data Access、VPC・ファイアウォールルール（グローバル）、シンク、Pub/Sub トピック・サブスクリプション。
- 注意: 「NOT 大阪」なので、東京・大阪以外の地域やグローバルなリソースも全部 h に入る。今は東京・大阪しか使わない前提なので問題ない。別の地域を使い始めたら見直す。

---

## 2. ログ一覧（必要／不要と置き場所）

- **【想定値】** = 実ログで確かめていない値（資料・ドキュメントからの想定）。包含フィルタには含めてある。実ログが出たら見直す。
- 「地域の出どころ」= 大阪用の条件のどの行で大阪と判定されるか（東京用は NOT なので、当たらなければ東京）。

| 資料 No | ログ | log_id / 条件 | resource.type（地域ラベル） | 地域の出どころ | 必要 | 東京 | 大阪 | Datadog | `_Required` | `_Default` | 検証 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 監査: Admin Activity（環境のリソース） | `cloudaudit.googleapis.com/activity` | 各種 | `zone` / `region` / `location` / `resourceName` | ○ | ○ | ○ | ○ | ○ | － | ○ |
| 1, 9, 16, 17 | 監査: Admin Activity（共通: IAM・Resource Manager・VPC・FW ルール・シンク・Pub/Sub） | 同上 | `audited_resource`、`gce_network`、`gce_firewall_rule` など（地域なし） | なし → 東京 | ○ | **○** | － | ○ | ○ | － | ○ |
| 16 | 監査: VPC Peering | 同上 | `gce_network`（地域なし）**【想定値】** | なし → 東京 **【想定値】** | ○ | ○ | － | ○ | ○ | － | 未（VPC の監査はグローバルで確認済み） |
| 2 | 監査: System Event | `cloudaudit.googleapis.com/system_event` | `gce_instance`（`zone`）など | `zone` | ○ | ○ | ○ | ○ | ○ | － | ○ `guestTerminate`、MIG の `repair.recreateInstance` |
| 3 | 監査: Policy Denied | `cloudaudit.googleapis.com/policy` | **【想定値】** 拒否されたリソースによる | **【想定値】** リソースに地域があればその地域、なければ東京 | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | 未 |
| 4, 24 | Data Access: CAS（証明書発行 DATA_WRITE） | `cloudaudit.googleapis.com/data_access` ＋ `privateca` | `audited_resource` | `resourceName` | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | ○ |
| 4, 18 | Data Access: SCC（通知設定 DATA_WRITE） | 同上 ＋ `securitycenter` | `audited_resource`（`locations/global`） | なし → 東京 | ○ | **○** | － | ○ | － | 除外しなければ ○ | ○ |
| 4, 26 | Data Access: Oracle ADB **【想定値】** | 同上 ＋ `oracledatabase` | **【想定値】** `audited_resource`、`resourceName = projects/<PJ>/locations/<地域>/autonomousDatabases/<名前>` | `resourceName` **【想定値】** | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | 未（未契約） |
| 4, 22 | Data Access: KMS（Get = ADMIN_READ、Encrypt / Decrypt = **DATA_READ**） | 同上 ＋ `cloudkms` | `cloudkms_cryptokey`（`location`） | － | **×**（資料: 管理操作のみ） | × | × | × | － | ○ | ○（外れることを確認） |
| 4 | Data Access: その他（GCS・Certificate Manager 参照・OS Login・Pub/Sub の Get・Service Provisioning） | 同上 | 各種 | － | **×** | × | × | × | － | ○ | ○（外れることを確認） |
| 5 | VPC Flow Logs | `compute.googleapis.com/vpc_flows` | `gce_subnetwork`（`location`） | `location` | ○ | ○ | ○ | × | － | 除外しなければ ○ | ○ |
| 6 | Firewall Rules Logging | `compute.googleapis.com/firewall` | `gce_subnetwork`（`location`） | `location` | ○ | ○ | ○ | DENIED のみ | － | 除外しなければ ○ | ○ |
| 7 | Cloud DNS Query Logs | － | － | － | ×（資料で不要） | × | × | × | － | － | 未 |
| 8 | LB リクエストログ | `loadbalancing.googleapis.com/requests` | `internal_http_lb_rule`（`region`） | `region` | ○ | ○ | ○ | 4xx / 5xx のみ | － | 除外しなければ ○ | ○ |
| 8 | ヘルスチェックログ | `compute.googleapis.com/healthchecks` | `gce_instance_group`（`location` = ゾーン） | `location` | ○ | ○ | ○ | 状態遷移のみ | － | 除外しなければ ○ | ○ |
| 13 | Backup and DR: バックアップ・リストアのジョブ | `backupdr.googleapis.com/bdr_backup_restore_jobs` | `backupdr.googleapis.com/BackupDRProject`（`location` = 地域） | `location` | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | **○**（今回追加。手動 `ON_DEMAND_BACKUP` と定期 `SCHEDULED_BACKUP` の RUNNING・SUCCESSFUL・FAILED） |
| 13 | Backup and DR: 保護対象の関連付けのジョブ | `backupdr.googleapis.com/bdr_backup_plan_association_source_jobs` | `backupdr.googleapis.com/BackupPlanAssociation`（`location` = **ゾーン**） | `location` | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | **○**（今回追加） |
| 13 | Backup and DR: バックアッププランのジョブ（資料の記載） | `backupdr.googleapis.com/bdr_backup_plan_jobs` | `backupdr.googleapis.com/BackupPlan` **【想定値】** | `location` **【想定値】** | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | **出なかった**（手動・定期とも。結果は `bdr_backup_restore_jobs` に出る） |
| 13 | 監査: Backup and DR（ボールト・プラン・関連付けの作成、`TriggerBackup`） | `activity` ＋ `backupdr` | `audited_resource` | `resourceName`（`/locations/<地域>/`） | ○ | ○ | ○ | ○ | ○ | － | ○ |
| 14 | Cloud Storage（管理） | `activity` | `gcs_bucket`（`location`） | `location` | ○ | ○ | ○ | ○ | ○ | － | ○ |
| 18 | SCC 設定変更（ミュートルール・通知設定の作成・更新・削除） | `activity`（ミュートルール）／`data_access` DATA_WRITE（通知設定） ＋ `securitycenter` | `audited_resource`（地域なし） | なし → 東京 | ○ | **○** | － | ○ | ○（activity のみ） | － | ○ |
| 18 | SCC: 検出結果のミュート（`SetMute`） | **プロジェクトには出なかった**（9.1） | － | － | ○ | 【想定値】出ない | － | － | － | － | △（組織のログは権限が無く未確認） |
| 19 | SCC Findings | （ログではない） | － | － | － | 入れられない | － | Pub/Sub 通知で別送 | － | － | **○**（9.1。Pub/Sub 通知に届いた。Logging には出ない） |
| 20 | Cloud Monitoring | － | － | － | ×（資料で不要） | × | × | × | － | － | 未 |
| 21 | MIG: ヘルス状態の変化（自動修復のきっかけ） | `compute.googleapis.com/instance_group_manager_events` | `gce_instance_group_manager`（`location` = 地域） | `location` | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | **○**（今回追加。`TIMEOUT` / `HEALTHY`） |
| 21 | MIG: 自動修復（再作成） | `system_event` の `compute.instances.repair.recreateInstance` | `gce_instance`（`zone`） | `zone` | ○ | ○ | ○ | ○ | ○ | － | **○** |
| 21 | MIG: 管理操作（作成・更新・インスタンス分散） | `activity` / `system_event` | `gce_instance_group_manager`（`location`） | `location` / `resourceName`（`/regions/<地域>/`） | ○ | ○ | ○ | ○ | ○ | － | **○** |
| 22 | KMS: 管理操作（キーリング・鍵の作成・更新・IAM） | `activity` ＋ `cloudkms` | `cloudkms_keyring` / `cloudkms_cryptokey`（`location`） | `location` | ○ | ○ | ○ | ○ | ○ | － | **○** |
| 23 | Certificate Manager: 期限ログ | `certificatemanager.googleapis.com/certificates_expiry` | `certificatemanager.googleapis.com/Project`（`location` = 証明書の地域、グローバル証明書は `global`） | `location` | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | **○**（10 章。`CLOSE_TO_EXPIRY`・`EXPIRED` を確認。東京のバケットに入った） |
| 25 | Scheduler 実行ログ | `cloudscheduler.googleapis.com/executions` | `cloud_scheduler_job`（`location`） | `location` | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | ○ |
| 26 | Oracle ADB: リソースログ **【想定値】** | `resource.type="oracledatabase.googleapis.com/AutonomousDatabase"` **【想定値】** | 同左（`location` **【想定値】**） | `location` **【想定値】** | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | 未（未契約） |
| 26 | 監査: Oracle ADB（作成・削除・更新）**【想定値】** | `activity` ＋ `oracledatabase` | `audited_resource` **【想定値】** | `resourceName` **【想定値】** | ○ | ○ | ○ | ○ | ○ | － | 未（未契約） |
| （資料外） | VM のゲスト側のログ（GCEGuestAgent、起動スクリプト、OSConfigAgent、shielded_vm_integrity など） | 各種 | `gce_instance` | － | **×** | × | × | × | － | ○ | ○（外れることを確認） |

- `_Default` 列の「除外しなければ ○」: `_Default` に h・d と同じ条件の除外を入れると、h・d に入るログは `_Default` に入らなくなる（二重取り込みを防ぐ。資料 7.3）。
- `_Required` に入るログ（Admin Activity・System Event）は h・d にもコピーされる。量は小さい（資料 9 章 No.6）。
- 大阪での確認は Scheduler だけ（d は Scheduler 1 本の方針）。他のログの大阪側は「東京で確認したラベルの値が `asia-northeast2` になる」前提（ラベル名は地域に依存しない）。

---

## 3. 包含フィルタ（v2）: 東京用・大阪用

### 3.1 シンクとバケット

| 用途 | シンク | 宛先のログバケット |
|---|---|---|
| **東京用**（h ＋ 共通） | `<sys>-h-log-bucket-sink` | `projects/<PJ>/locations/asia-northeast1/buckets/<sys>-h-log-bucket-01` |
| **大阪用**（d） | `<sys>-d-log-bucket-sink` | `projects/<PJ>/locations/asia-northeast2/buckets/<sys>-d-log-bucket-01` |

どちらのフィルタも **「① 取り込むログの種類」AND「② 地域の条件」** の 2 つの部分でできている。

| 部分 | 東京用 | 大阪用 | 意味 |
|---|---|---|---|
| ① 取り込むログの種類 | 同じ | 同じ | 資料のログ一覧に載っている種類だけ。これに当たらないログ（VM のゲスト側のログ、GCS・Certificate Manager 参照・OS Login の Data Access など）はどちらにも入らず `_Default` に残る |
| ② 地域の条件 | **`AND NOT (大阪の条件)`** | **`AND (大阪の条件)`** | 大阪のものは大阪用へ。**それ以外（東京のもの ＋ 東京・大阪に分けられない共通のもの）は全部東京用へ** |

東京用を「AND（東京の条件）」ではなく「AND NOT（大阪の条件）」にしているのは、IAM・SCC・VPC・ファイアウォールルールなどの共通ログが地域を持たず、「東京の条件」には当たらないため。「大阪ではないもの」とすれば共通ログも東京用に入り、共通ログを 1 つずつ列挙しなくてよい。東京用と大阪用は重ならず、①に当たるログはどちらかに必ず入る。

### 3.2 東京用（`<sys>-h-log-bucket-sink`）の包含フィルタ（全文）

```
(
  -- (1) 監査ログ（資料 No.1〜3、9、11〜18、21〜26。KMS・MIG・Backup and DR の管理操作もここで入る）
  log_id("cloudaudit.googleapis.com/activity")
  OR log_id("cloudaudit.googleapis.com/system_event")
  OR log_id("cloudaudit.googleapis.com/policy")
  -- (2) Data Access は証跡として必要なサービスだけ（CAS の証明書発行・SCC・Oracle ADB【想定値】）
  --     KMS の Data Access（Encrypt / Decrypt など）は資料の方針（管理操作のみ）どおり入れない
  OR (
    log_id("cloudaudit.googleapis.com/data_access")
    AND protoPayload.serviceName=("privateca.googleapis.com" OR "securitycenter.googleapis.com" OR "oracledatabase.googleapis.com")
  )
  -- (3) サービスのログ（資料 No.5、6、8、13、21、23、25、26）
  OR log_id("compute.googleapis.com/vpc_flows")
  OR log_id("compute.googleapis.com/firewall")
  OR log_id("loadbalancing.googleapis.com/requests")
  OR log_id("compute.googleapis.com/healthchecks")
  OR log_id("cloudscheduler.googleapis.com/executions")
  OR log_id("certificatemanager.googleapis.com/certificates_expiry")             -- 証明書の期限ログ（No.23）
  OR log_id("compute.googleapis.com/instance_group_manager_events")              -- MIG のヘルス状態の変化（No.21）
  OR log_id("backupdr.googleapis.com/bdr_backup_restore_jobs")                   -- バックアップ・リストアのジョブ（No.13）
  OR log_id("backupdr.googleapis.com/bdr_backup_plan_association_source_jobs")   -- 保護対象の関連付けのジョブ（No.13）
  OR log_id("backupdr.googleapis.com/bdr_backup_plan_jobs")                      -- 【想定値】資料の記載（No.13。今回は出ていない）
  OR resource.type="oracledatabase.googleapis.com/AutonomousDatabase"            -- 【想定値】ADB のリソースログ（No.26。未契約）
)
AND NOT (
  resource.labels.location=~"^asia-northeast2"          -- Flow Logs・FW ログ・Scheduler 実行・ヘルスチェック（ゾーン値）など
  OR resource.labels.region="asia-northeast2"            -- 内部 ALB のリクエストログ、転送ルールの監査ログ
  OR resource.labels.zone=~"^asia-northeast2-"           -- VM・ディスクの監査ログ
  OR protoPayload.resourceName:"/locations/asia-northeast2"  -- Scheduler・Certificate Manager・CAS・ログバケットの監査ログ
  OR protoPayload.resourceName:"/regions/asia-northeast2/"   -- Compute（リージョンのリソース）の監査ログ
  OR protoPayload.resourceName:"/zones/asia-northeast2-"     -- Compute（ゾーンのリソース）の監査ログ
)
```

### 3.3 大阪用（`<sys>-d-log-bucket-sink`）の包含フィルタ（全文）

```
(
  -- (1) 監査ログ（資料 No.1〜3、9、11〜18、21〜26。KMS・MIG・Backup and DR の管理操作もここで入る）
  log_id("cloudaudit.googleapis.com/activity")
  OR log_id("cloudaudit.googleapis.com/system_event")
  OR log_id("cloudaudit.googleapis.com/policy")
  -- (2) Data Access は証跡として必要なサービスだけ（CAS の証明書発行・SCC・Oracle ADB【想定値】）
  --     KMS の Data Access（Encrypt / Decrypt など）は資料の方針（管理操作のみ）どおり入れない
  OR (
    log_id("cloudaudit.googleapis.com/data_access")
    AND protoPayload.serviceName=("privateca.googleapis.com" OR "securitycenter.googleapis.com" OR "oracledatabase.googleapis.com")
  )
  -- (3) サービスのログ（資料 No.5、6、8、13、21、23、25、26）
  OR log_id("compute.googleapis.com/vpc_flows")
  OR log_id("compute.googleapis.com/firewall")
  OR log_id("loadbalancing.googleapis.com/requests")
  OR log_id("compute.googleapis.com/healthchecks")
  OR log_id("cloudscheduler.googleapis.com/executions")
  OR log_id("certificatemanager.googleapis.com/certificates_expiry")             -- 証明書の期限ログ（No.23）
  OR log_id("compute.googleapis.com/instance_group_manager_events")              -- MIG のヘルス状態の変化（No.21）
  OR log_id("backupdr.googleapis.com/bdr_backup_restore_jobs")                   -- バックアップ・リストアのジョブ（No.13）
  OR log_id("backupdr.googleapis.com/bdr_backup_plan_association_source_jobs")   -- 保護対象の関連付けのジョブ（No.13）
  OR log_id("backupdr.googleapis.com/bdr_backup_plan_jobs")                      -- 【想定値】資料の記載（No.13。今回は出ていない）
  OR resource.type="oracledatabase.googleapis.com/AutonomousDatabase"            -- 【想定値】ADB のリソースログ（No.26。未契約）
)
AND (
  resource.labels.location=~"^asia-northeast2"          -- Flow Logs・FW ログ・Scheduler 実行・ヘルスチェック（ゾーン値）など
  OR resource.labels.region="asia-northeast2"            -- 内部 ALB のリクエストログ、転送ルールの監査ログ
  OR resource.labels.zone=~"^asia-northeast2-"           -- VM・ディスクの監査ログ
  OR protoPayload.resourceName:"/locations/asia-northeast2"  -- Scheduler・Certificate Manager・CAS・ログバケットの監査ログ
  OR protoPayload.resourceName:"/regions/asia-northeast2/"   -- Compute（リージョンのリソース）の監査ログ
  OR protoPayload.resourceName:"/zones/asia-northeast2-"     -- Compute（ゾーンのリソース）の監査ログ
)
```

- `--` 以降はコメント（Logging のクエリ言語では `--` から行末までがコメント）。
- 大阪の条件を 6 行に分けているのは、地域を表すラベル名がリソースの種類によって違うため（`location` / `region` / `zone`、ラベルが無く `resourceName` にだけ地域がある監査ログもある）。1 行だけだと一部のログが大阪用に入らず、東京用に入ってしまう。
- 東京用と大阪用で違うのは、最後の `AND NOT (` と `AND (` の部分だけ。

### 3.4 その他のシンク

| シンク | 宛先 | 包含フィルタ |
|---|---|---|
| `<sys>-datadog-logs-sink` | `pubsub.googleapis.com/projects/<PJ>/topics/<sys>-datadog-logs` | v1（`logs_summary.md` 2 章。資料 7.4 ＋ SCC の Data Access）に、`instance_group_manager_events`、`bdr_backup_restore_jobs`、`bdr_backup_plan_association_source_jobs` を追加（11 章） |
| `_Default` の除外（任意。資料 7.3） | － | 3.2 または 3.3 の **① の部分だけ**（東京用と大阪用を合わせると、① に当たるログ全部になるため） |

### 3.5 Terraform との対応

`log-sources/sinks.tf` では、① を `local.needed_filter`、大阪の条件を `local.region_filter["d"]` として組み立てている（東京用 = `(needed_filter) AND NOT (region_filter["d"])`、大阪用 = `(needed_filter) AND (region_filter["d"])`）。Data Access のサービスは変数 `env_bucket_data_access_services`、共通ログの行き先は `common_env`（既定 `h`）。

---

## 4. 星取表: ログ × 包含フィルタ（実ログでの一致件数）

2026-12-03 16:20:50〜16:56:00（UTC）の実ログ 5582 件に、条件式を当てた件数。v1 = 地域だけ（`logs_summary.md` の案 C）。

| ログ | 全件 | v1 h | v1 d | **v2 h** | **v2 d** | Datadog | v2 の判定 |
|---|---|---|---|---|---|---|---|
| 監査: VM（`instances`） | 37 | 37 | 0 | 37 | 0 | 37 | ○ |
| 監査: ディスク・IG・サブネット | 14 | 14 | 0 | 14 | 0 | 14 | ○ |
| 監査: LB 部品（転送ルール・URL マップ・BES・HC・プロキシ・アドレス） | 16 | 16 | 0 | 16 | 0 | 16 | ○ |
| 監査: **VPC・ファイアウォールルール（グローバル）** | 18 | **0** | 0 | **18** | 0 | 18 | ○ 共通 → h |
| 監査: **IAM**（SA 作成・`actAs`） | 20 | **0** | 0 | **20** | 0 | 20 | ○ 共通 → h |
| 監査: **Resource Manager**（プロジェクトの `SetIamPolicy`） | 5 | **0** | 0 | **5** | 0 | 5 | ○ 共通 → h |
| 監査: **SCC 設定変更** | 1 | **0** | 0 | **1** | 0 | 1 | ○ 共通 → h |
| 監査: **Pub/Sub**（トピック・サブスクリプション） | 5 | **0** | 0 | **5** | 0 | 5 | ○ 共通 → h |
| 監査: Logging（バケット・シンク） | 5 | 1 | 1 | 4 | 1 | 5 | ○ 大阪のバケット作成は d、他は h |
| 監査: Cloud Storage（バケット作成） | 1 | 1 | 0 | 1 | 0 | 1 | ○ |
| 監査: Certificate Manager・CAS | 10 | 10 | 0 | 10 | 0 | 10 | ○ |
| 監査: Scheduler h | 64 | 64 | 0 | 64 | 0 | 64 | ○ |
| 監査: Scheduler d | 12 | 0 | 12 | 0 | 12 | 12 | ○ |
| 監査: System Event（`guestTerminate`） | 1 | 1 | 0 | 1 | 0 | 1 | ○ |
| Data Access: CAS 発行 | 2 | 2 | 0 | 2 | 0 | 2 | ○ |
| Data Access: **SCC** | 1 | **0** | 0 | **1** | 0 | 1 | ○ 共通 → h |
| Data Access: GCS | 10 | 10 | 0 | **0** | 0 | 0 | ○ 不要として除外 |
| Data Access: Certificate Manager 参照（ADMIN_READ） | 4 | 4 | 0 | **0** | 0 | 0 | ○ 不要として除外 |
| Data Access: OS Login（自動） | 14 | 14 | 0 | **0** | 0 | 0 | ○ 不要として除外 |
| Data Access: Pub/Sub（`GetTopic` など） | 2 | 0 | 0 | 0 | 0 | 0 | ○ 不要として除外 |
| Data Access: Service Provisioning | 4 | 0 | 0 | 0 | 0 | 0 | ○ 不要として除外 |
| VPC Flow Logs | 2175 | 2175 | 0 | 2175 | 0 | 0 | ○ |
| Firewall ALLOWED | 2282 | 2282 | 0 | 2282 | 0 | 0 | ○ |
| Firewall DENIED | 22 | 22 | 0 | 22 | 0 | 22 | ○ |
| LB リクエスト（5xx 以外 / 5xx） | 222 / 58 | 全件 | 0 | 全件 | 0 | 0 / 58 | ○ |
| ヘルスチェック（状態遷移 / UNHEALTHY→UNHEALTHY） | 15 / 4 | 全件 | 0 | 全件 | 0 | 15 / 0 | ○ |
| Scheduler 実行 h（INFO / ERROR） | 20 / 2 | 全件 | 0 | 全件 | 0 | 全件 | ○ |
| Scheduler 実行 d | 6 | 0 | 6 | 0 | 6 | 6 | ○ |
| **VM のゲスト側のログ** | 529 | **529** | 0 | **0** | 0 | 0 | ○ 不要として除外 |
| その他（`ping`） | 1 | 0 | 0 | 0 | 0 | 0 | ○ 不要 |
| **合計** | **5582** | 5503 | 19 | **4999** | **19** | 335 | |

- v2 の h ＋ d（4999 ＋ 19 = 5018 件）は、全件 5582 から不要なログ 564 件（VM のゲスト側 529、不要な Data Access 34、`ping` 1）を引いた件数と一致した。h と d の重なりは 0。
- h は v1 から 504 件減った（外れたもの 557 件: VM のゲスト側 529、不要な Data Access 28。新たに入った共通ログ 53 件）。
- 共通ログ（VPC・FW ルール・IAM・Resource Manager・SCC・Pub/Sub・シンク）は v1 では h・d のどちらにも入らなかったが、v2 では全部 h に入った。

---

## 5. 実際のシンクでの確認（v2）

17:23 UTC に v2 のフィルタを apply。h バケットに VM のゲスト側のログが届かなくなったのは 17:27 から（反映まで約 4 分）。17:29〜17:31 にイベント（Scheduler h / d、ファイアウォールルールの一時無効化、SCC のミュートルール更新、GCS の読み書き、Certificate Manager の参照）を出し、17:28:00〜17:32:30 のログ 543 件で、条件式の一致件数と実際にバケットに届いた件数を比べた。

| ログ | 全件 | 東京用の条件 | 実際に東京のバケット | 大阪用の条件 | 実際に大阪のバケット |
|---|---|---|---|---|---|
| Firewall ALLOWED / DENIED | 265 / 4 | 265 / 4 | 265 / 4 | 0 | 0 |
| VPC Flow Logs | 206 | 206 | 206 | 0 | 0 |
| LB リクエスト（5xx 以外 / 5xx） | 36 / 7 | 36 / 7 | 36 / 7 | 0 | 0 |
| ヘルスチェック（状態遷移） | 4 | 4 | 4 | 0 | 0 |
| Scheduler 実行 h（INFO / ERROR） | 1 / 1 | 1 / 1 | 1 / 1 | 0 | 0 |
| Scheduler 実行 d | 2 | 0 | 0 | 2 | 2 |
| 監査: Scheduler h / d | 2 / 2 | 2 / 0 | 2 / 0 | 0 / 2 | 0 / 2 |
| 監査: VM | 1 | 1 | 1 | 0 | 0 |
| 監査: **ファイアウォールルール（共通）** | 4 | 4 | **4** | 0 | 0 |
| 監査: **SCC ミュートルール更新（共通）** | 1 | 1 | **1** | 0 | 0 |
| Data Access: GCS（不要） | 6 | 0 | **0** | 0 | 0 |
| Data Access: Certificate Manager 参照（不要） | 1 | 0 | **0** | 0 | 0 |
| **合計** | 543 | 532 | **532** | 4 | **4** |

- **条件式と実際の振り分けは完全に一致**（東京 532 = 532、大阪 4 = 4）。共通ログは東京のバケットに入り、不要な Data Access はどちらにも入らなかった。
- VM のゲスト側のログ（不要）は、この時間帯には出ていなかった（大量に出るのは VM の起動・再起動時）。17:36 に出た `MWLIDExtension` は **`_Default` にだけ入り、東京のバケットには入らなかった** ことを別に確認した。


### 5.1 共通ログ（IAM 権限変更・SCC 通知設定）の追加確認

18:15 UTC に、プロジェクトの IAM で `demo-h-scheduler-sa` に `roles/logging.viewer` を付与してすぐ取り消し、SCC の通知設定 `demo-h-scc-notify-01` の説明を更新した（ユーザーの承認を得て実施）。

| 操作 | ログ | 東京のバケット | 大阪のバケット | `_Required` | `_Default` |
|---|---|---|---|---|---|
| IAM 付与（`SetIamPolicy`、`bindingDeltas.action = ADD`） | Admin Activity（Resource Manager） | **○** | × | ○ | × |
| IAM 取り消し（`SetIamPolicy`、`REMOVE`） | 同上 | **○** | × | ○ | × |
| SCC 通知設定の更新（`UpdateNotificationConfig`） | Data Access（DATA_WRITE） | **○** | × | × | ○ |

- 共通ログ（IAM・SCC）は、どちらも東京のバケットに入った。大阪のバケットには入らなかった。
- `_Default` には除外を入れていないので、Data Access は `_Default` と東京のバケットの両方に入る（除外を入れれば東京だけになる。3.4）。
- 権限を付与した SA 名やロールは `protoPayload.serviceData.policyDelta.bindingDeltas` に入る。`resourceName` は `projects/<PJ>` で、地域は無い。
- Datadog（Pub/Sub）への到達は、確認用のメッセージ取得スクリプトの誤りでメッセージを受信済みにしてしまったため、確認できなかった。条件式（Admin Activity 全部、SCC の Data Access）では送られる側に入る。

---

## 6. さらに絞る場合（任意）

v2 の h（4999 件 / 35 分、3 台の小さな構成）のうち、**Flow Logs（2175）と Firewall ALLOWED（2282）で 9 割**を占める。どちらも資料では「必要」（環境別バケットで 30 日）だが、量を減らしたい場合の選択肢:

| 対象 | 方法 | 影響 |
|---|---|---|
| VPC Flow Logs | サブネットのサンプリング率・集約間隔を下げる（今は 1.0・5 秒） | 量は発生元で減る。除外しても生成料金はかかる（資料 K6・10.2） |
| Firewall ALLOWED | NEEDED を `log_id("compute.googleapis.com/firewall") AND jsonPayload.disposition="DENIED"` にする、またはヘルスチェック許可などのルールだけログを無効にする | ALLOWED の調査ができなくなる。ヘルスチェックのプローブ（5 秒ごと × 台数）が ALLOWED の大半 |
| LB リクエスト | NEEDED を `httpRequest.status>=400` に限定、またはバックエンドのサンプリング率を下げる | 正常系のアクセス記録が残らない |

---

## 7. Data Access の整理（v2 で更新）

| サービス | 種類 | 記録された操作 | 有効化 | v2 の行き先 |
|---|---|---|---|---|
| Certificate Authority Service | DATA_WRITE | `CreateCertificate` | 必要 | h / d（地域）＋ Datadog |
| Security Command Center | DATA_WRITE | `CreateNotificationConfig`、`UpdateNotificationConfig` | 必要 | **h（共通）** ＋ Datadog |
| Oracle ADB | DATA_READ / WRITE | － | 必要 | h / d ＋ Datadog（未検証） |
| Certificate Manager | ADMIN_READ | `GetCertificate`、`ListCertificates` | 任意 | `_Default` のみ |
| Cloud KMS | ADMIN_READ / **DATA_READ** | `GetCryptoKey` など（ADMIN_READ）、`Encrypt`・`Decrypt`（**DATA_READ**。CMEK では Compute Engine のサービスエージェント） | 任意（資料: 管理操作のみ） | `_Default` のみ（11.1） |
| Cloud Storage | DATA_READ / WRITE | `objects.get` / `list` / `create` / `delete` など（4 操作で 10 件） | 任意 | `_Default` のみ |
| Pub/Sub | DATA_READ / WRITE | **`GetTopic`・`GetSubscription`（Terraform の refresh）は記録された。publish・pull は記録されなかった** | 任意 | `_Default` のみ |
| OS Login | － | `ListLoginProfiles`（VM のゲストエージェント。設定なしで出る） | 不要（自動） | `_Default` のみ |
| Service Provisioning | DATA_READ / WRITE | API の有効化などに伴うもの（設定なしで出た） | 不要（自動） | `_Default` のみ |

- 資料 B9（Datadog 転送トピックの publish・pull が監査ログになり、Datadog に送られてループ）: この検証では **publish・pull は Data Access に記録されなかった** ので、ループは起きない。記録されるのはトピック・サブスクリプションの参照（Get）だけ。どちらにしても Datadog 条件は Data Access をサービスで絞っているので、ループしない。
- Certificate Manager の `CreateCertificate` は Admin Activity（資料 B4 のとおり）。
- 設定はサービス単位で上書きされる（Terraform の `google_project_iam_audit_config`）。反映に数分かかる。

---

## 8. 注意点（v1 から引き続き）

| # | 内容 |
|---|---|
| 1 | VM を停止しても、ヘルスチェックの UNHEALTHY 遷移ログは出ない（停止した VM はヘルスチェックの対象から外れる）。VM 停止は監査ログで検知する |
| 2 | Scheduler の `CreateJob` は 1 回で監査ログが 2 件。1 件目は `resourceName` が親の場所（`…/locations/<地域>`） |
| 3 | シンクは作成から約 4〜5 分たってから振り分けを始めた |
| 4 | Pub/Sub 宛てのシンクは、Logging のサービスエージェントを先に作る必要があった（`log-sources/RESULTS.md` 4 章） |
| 5 | SCC の Findings はログではない。Pub/Sub 通知で送る（`logs_summary.md` 9 章） |
| 6 | Firewall ログのルール名は `jsonPayload.rule_details.reference`、VM 名は `jsonPayload.instance.vm_name`（`logs_summary.md` 8 章） |

---

## 9. 未検証・想定値の一覧

| 項目 | 状態 | 包含フィルタでの扱い |
|---|---|---|
| Certificate Manager の期限ログ（No.23） | **確認済み**（10 章） | 実ログで確認した `log_id` と `location` ラベルで振り分け |
| Backup and DR の `bdr_backup_plan_jobs`（No.13） | **手動・定期のどちらのバックアップでも出なかった**（定期バックアップは 12/03 23:47 に実行され、`bdr_backup_restore_jobs` に `SCHEDULED_BACKUP` として出た。11.3） | 【想定値】資料どおり残してある（害は無い。不要なら削除可） |
| Oracle ADB（No.26） | 未契約のため未検証（12 章） | 【想定値】リソースログ・監査ログ・Data Access を入れてある |
| Policy Denied（No.3） | 拒否を起こす構成（VPC Service Controls など）が無い | 【想定値】`log_id` で入れてある |
| VPC Peering（No.16） | 未作成。VPC の監査ログはグローバル（地域なし）で確認済み | 【想定値】Admin Activity で入る。地域が無いので東京 |
| 大阪のログ（Scheduler 以外） | d は Scheduler 1 本の方針 | 【想定値】東京で確認したラベル名に `asia-northeast2` が入る前提 |
| SCC Findings の Pub/Sub 通知 | **確認済み**（9.1） | ログではないので対象外 |
| SCC の検出結果のミュート（`SetMute`）の監査ログ | プロジェクトのログには出なかった。検出結果は組織の下のリソース（`organizations/<組織>/sources/...`）なので、組織のログに出ている可能性。組織のログは権限が無く未確認 | － |
| Datadog（Pub/Sub）への到達の全件確認 | 一部のみ（11.4） | － |
| `_Default` の除外 | 未適用（削除まで試さなかった） | － |

### 9.1 SCC Findings（No.19）の結果

- VM 作成（12/03 16:21 UTC）から約 15 時間後の **12/04 07:13 UTC に、48 件の Findings がまとめて出た**（Security Health Analytics の定期スキャンと思われる。`findingClass = MISCONFIGURATION`）。
  - `COMPUTE_VPC_ADVANCED_FLOW_LOGS_DISABLED`（LOW）41 件、`OPEN_RDP_PORT`・`OPEN_SSH_PORT`（HIGH、`default` VPC の既定ルール）、`DEFAULT_NETWORK`、`SKIP_DEFAULT_NETWORK_CREATION_ORG_POLICY`、`COMPUTE_SECURE_BOOT_DISABLED`（MIG の VM）、`OS_LOGIN_DISABLED`。
- **Pub/Sub 通知（`demo-h-scc-notify-01`、`state="ACTIVE"`）には 07:13:56 から届いた**（約 4 秒後）。メッセージの中身は `finding`、`resource`、`notificationConfigName`。
- **Cloud Logging には何も出なかった**（Findings の作成はログにならない）。Datadog に送るなら Pub/Sub 通知を使う、という 8 章 No.5 の結論どおり。
- 検出結果のミュート（`set-mute` で MUTED → UNMUTED）は反映されたが、**プロジェクトの監査ログには出なかった**。検出結果の名前が `organizations/<組織>/sources/<ソース>/locations/global/findings/<ID>` なので、組織の監査ログに書かれている可能性がある（組織の権限が無く未確認）。
- 削除時: `DeleteMuteConfig`（Admin Activity）、`DeleteNotificationConfig`（Data Access、DATA_WRITE）がプロジェクトに出た。

---

## 10. 証明書の期限ログ（No.23）の詳細

### 10.1 ドキュメントの記載（[Logs and metrics](https://docs.cloud.google.com/certificate-manager/docs/logs-metrics)、検索結果の要約。ページ本文は取得できていない）

| 項目 | 内容 |
|---|---|
| ログ名 | `certificatemanager.googleapis.com%2Fcertificates_expiry` |
| 状態 | `jsonPayload.state` = `CLOSE_TO_EXPIRY` / `EXPIRED` |
| 自己管理の証明書 | **期限の 10 日前から、1 日 1 回** `CLOSE_TO_EXPIRY` を出す |
| Google マネージドの証明書 | 期限の 5〜10 日前から（有効期間と更新による） |
| 有効化 | 常に有効（設定不要）。ログは期限の情報だけ |
| 1 日のうちいつ出るか、期限切れのあと出続けるか、LB で使われていない証明書も対象か、リソースの形（地域ラベル） | **記載が見つからない【要確認】** |

- Google のフォーラムに「自分で期限切れの証明書を作ってテストしてもログが出ない」という報告が複数ある（[1](https://discuss.google.dev/t/no-log-for-certificate-expiration-in-certificate-manager/138280)、[2](https://discuss.google.dev/t/certificate-manager-certificates-logs-expiration/189781)）。サポートから正しいログを案内された、という書き込みもある。

### 10.2 今回の結果（12/04 16:33 UTC に確認）

| 時刻（UTC） | 状態 | 対象 | resource.type / `location` | severity |
|---|---|---|---|---|
| 12/04 05:41:42 | `EXPIRED` | `demo-h-cert-02`（2 回目。02:29 に期限切れ） | `certificatemanager.googleapis.com/Project` / `asia-northeast1` | WARNING |
| 12/04 05:41:42 | `CLOSE_TO_EXPIRY` | `demo-h-cert-03`（期限 12/08 23:29） | 同上 / `asia-northeast1` | WARNING |
| 12/04 06:39:22 | `CLOSE_TO_EXPIRY` | `demo-h-gcert-01`（グローバル、期限 12/08 23:29） | 同上 / `global` | WARNING |

- 出なかったもの: `demo-h-cert-01`（期限まで 19 日。10 日前より前なので正しい）、`demo-h-cert-02` の 1 回目（12/03 16:20 作成、19:20 期限切れ。作成後〜削除まで 1 日 1 回の処理が走らなかった）。
- 東京のバケットに 3 件とも入った（大阪には 0 件）。`_Default` にも入った（除外なし）。Datadog への到達は、Pub/Sub から取得できた分には含まれず未確認。

**ログの中身**（`jsonPayload`）:

```json
{
  "@type": "type.googleapis.com/google.cloud.certificatemanager.logging.v1.CertificatesExpiry",
  "certificates": ["projects/<プロジェクト番号>/locations/asia-northeast1/certificates/demo-h-cert-03"],
  "count": "1",
  "expireTime": "2026-12-09T05:41:42.126018424Z",
  "state": "CLOSE_TO_EXPIRY"
}
```

### 10.3 分かったこと

| # | 内容 |
|---|---|
| 1 | **1 日 1 回のバッチ**で出る。リージョン証明書は 05:41 UTC（14:41 JST）、グローバル証明書は 06:39 UTC に出た。届くまで 1〜10 分 |
| 2 | **LB・証明書マップに付けていない（使われていない）証明書でも出る** |
| 3 | 期限切れの証明書は、期限切れ後の次のバッチで `EXPIRED` が出る。1 回目の cert-02 が出なかったのは、作成（16:20）から削除（23:31 の作り直し）までの間にバッチ（05:41 頃）が無かったため |
| 4 | **リソースは `certificatemanager.googleapis.com/Project`**（証明書ごとではなく、プロジェクト × 地域）。`resource.labels.location` に証明書の地域（グローバルは `global`）が入る → 東京用・大阪用の地域の条件（`location=~"^asia-northeast2"`）で振り分けられる。グローバル証明書は東京 |
| 5 | **証明書名は `jsonPayload.certificates`（配列）** に入る。名前はプロジェクト ID ではなく **プロジェクト番号**。`count` があるので、同じ地域・同じ状態の証明書は 1 件のログにまとめられる可能性がある（今回は 1 件ずつ。リージョンの 2 件は同じ時刻で別エントリだった） |
| 6 | `expireTime` は証明書の有効期限ではない（cert-03 の期限は 12/08 23:29 だが、ログは 12/09 05:41。`EXPIRED` ではログの時刻と同じ）。意味はドキュメントで未確認。**期限の日時はログからは分からない** |
| 7 | severity は `WARNING`（`EXPIRED` も `WARNING`） |

### 10.4 運用への影響（クリティカル）

- 期限ログは使える。ただし **1 日 1 回なので、検知は最大で約 1 日遅れる**。期限の 10 日前から出るので、運用上は十分間に合う。
- 資料 7.4・付録の Datadog の条件を名前で絞る場合は `jsonPayload.certificates:"<sys>-h-cm-"` を使う（`resourceName` や `resource.labels` に証明書名は無い）。複数の証明書が 1 件にまとめられる場合は、h と d の証明書が同じ地域なら混ざりうる（東京・大阪で地域が分かれていれば混ざらない）。
- アラートの条件: `log_id("certificatemanager.googleapis.com/certificates_expiry") AND jsonPayload.state=("CLOSE_TO_EXPIRY" OR "EXPIRED")`。`EXPIRED` も含める（資料の 7.4 は `CLOSE_TO_EXPIRY` だけの箇所がある）。
- 期限の日時は分からないので、通知には証明書名だけが入る。期限の日時が必要なら別途 `gcloud certificate-manager certificates describe` などで確認する。

---

## 11. KMS・MIG・Backup and DR の結果

2026-12-03 23:29 UTC に追加（`log-sources/extras.tf`）。すべて東京（h）。

| 資料 No | 作ったもの |
|---|---|
| 22 | キーリング `demo-h-kms-ring-01`、鍵 `demo-h-kms-key-01`、CMEK のディスク `demo-h-cmek-disk-01`（web-02 に接続）、KMS の Data Access（ADMIN_READ / DATA_READ / DATA_WRITE）を有効化 |
| 21 | リージョン MIG `demo-h-mig-01`（1 台）、自動修復用のヘルスチェック `demo-h-mig-hc-01`、専用 FW `demo-h-fw-allow-mig-hc` |
| 13 | バックアップボールト `demo-h-bkdr-vault-01`（最小強制保持 1 日）、プラン `demo-h-bkdr-plan-01`（毎日・保持 1 日）、関連付け `demo-h-bkdr-bpa-01`（batch-01） |

### 11.1 KMS

| 操作 | ログ | permissionType | 主体 | 必要 |
|---|---|---|---|---|
| `CreateKeyRing`、`CreateCryptoKey`、`UpdateCryptoKey`、`SetIamPolicy` | Admin Activity | ADMIN_WRITE | 作業ユーザー | ○ |
| `GetKeyRing`、`GetCryptoKey`、`GetIamPolicy` | Data Access | ADMIN_READ | 作業ユーザー | × |
| `Encrypt`、`Decrypt`（CMEK ディスクの作成・接続） | Data Access | **DATA_READ** | **Compute Engine のサービスエージェント**（`service-<番号>@compute-system...`） | × |
| `Encrypt`、`Decrypt`（gcloud で実行） | Data Access | DATA_READ | 作業ユーザー | × |

- リソースは `cloudkms_keyring` / `cloudkms_cryptokey` で、`location` ラベルに地域が入る → 地域の条件で振り分けられる。
- Encrypt / Decrypt は **DATA_WRITE ではなく DATA_READ**。`DATA_WRITE` だけ有効にしても暗号化・復号は記録されない。
- CMEK ディスクの暗号化・復号は、ディスクの作成・接続・VM 起動のときに出た（読み書きのたびではない）。
- 資料の方針（管理操作のみ）どおり、Data Access は h / d / Datadog に入れない（`_Default` のみ）。

### 11.2 MIG（自動修復）

FW `demo-h-fw-allow-mig-hc` を無効にしてヘルスチェックを失敗させた（23:47、23:56 の 2 回）。

| 時刻 | ログ | 内容 |
|---|---|---|
| 23:48:13 | `instance_group_manager_events` | `detailedHealthState: TIMEOUT` |
| 23:48:20 | `system_event` | `compute.instances.repair.recreateInstance`（`gce_instance`、`zone`） |
| 23:49:17 | `instance_group_manager_events` | `TIMEOUT`（再作成直後） |
| 23:49:42 | `instance_group_manager_events` | `HEALTHY` |

- `instance_group_manager_events` は資料に無いログ名。リソースは `gce_instance_group_manager`、`location` に地域が入る → 地域の条件で振り分けられる。**今回、包含フィルタと Datadog に追加した。**
- 失敗から再作成までは約 30 秒（`unhealthy_threshold` 3 × 10 秒）。
- MIG の作成は Admin Activity（`regionInstanceGroupManagers.insert`）と System Event（`instanceDistribution`）。

### 11.3 Backup and DR

| 時刻 | ログ | 内容 |
|---|---|---|
| 23:31 | `bdr_backup_plan_association_source_jobs` | 関連付けの作成 `CREATE` → `SUCCESSFUL` |
| 23:32 → 23:40 | `bdr_backup_restore_jobs` | 手動バックアップ `ON_DEMAND_BACKUP`: `RUNNING` → **`FAILED`**（ERROR） |
| 23:44 → 23:46 | 同上 | `RUNNING` → `SUCCESSFUL`（約 0.69 GiB） |
| 23:47 → 23:49 | 同上 | **定期バックアップ `SCHEDULED_BACKUP`**: `RUNNING` → `SUCCESSFUL`（毎日 03:00〜09:00 JST の枠の中） |
| 23:56 → 23:57 | 同上 | `RUNNING` → `SUCCESSFUL` |
| 12/04 00:04 | `bdr_backup_plan_details`、`bdr_backup_vault_details`、`bdr_protected_resource` | 1 日 1 回のレポート用のログ（プラン・ボールト・保護対象の状態）。資料に無い。レポート用途なので包含フィルタには入れていない（`_Default` のみ） |

- 1 回目の失敗理由: `VM's disk has CMEK/CSEK encryption key set but vault is not CMEK enabled`（batch-01 に CMEK ディスクを付けていたため）。**CMEK のディスクを持つ VM は、CMEK 対応のボールトでないとバックアップできない**。CMEK ディスクを web-02 に付け替えて成功させた。
- **資料の `bdr_backup_plan_jobs` は、手動・定期のどちらでも出なかった**。バックアップの結果は、定期バックアップも含めて `bdr_backup_restore_jobs` に出た（`jobCategory` = `SCHEDULED_BACKUP` / `ON_DEMAND_BACKUP`）。`bdr_backup_plan_jobs` は【想定値】として残してある。
- 主なフィールド: `jobCategory`（`ON_DEMAND_BACKUP` など）、`jobStatus`、`backupPlanName`、`backupVaultName`、`backupRule`、`sourceResourceName`（VM 名）、`errorMessage`。
- リソース: `bdr_backup_restore_jobs` は `backupdr.googleapis.com/BackupDRProject`（`location` = 地域）、関連付けのジョブは `BackupPlanAssociation`（`location` = **ゾーン**）。どちらも `location=~"^asia-northeast2"` で大阪と判定できる。
- **資料の Datadog アラート（`bdr_backup_plan_jobs` ＋ `jobCategory="SCHEDULED_BACKUP"` ＋ `jobStatus="FAILED"`）は、ログ名が違うので何も拾えない可能性が高い**。`log_id("backupdr.googleapis.com/bdr_backup_restore_jobs") AND jsonPayload.jobStatus="FAILED"`（カテゴリで絞らなければ手動の失敗も拾える）にする。

### 11.4 実際のシンクでの確認（23:56〜00:01）

フィルタ更新（23:50）から 5 分後にイベントを出した。

| ログ | 全件 | 東京 | 大阪 | Datadog（一部のみ） | `_Default` |
|---|---|---|---|---|---|
| `bdr_backup_restore_jobs`（RUNNING / SUCCESSFUL） | 2 | 2 | 0 | 2 | 2 |
| 監査: Backup and DR `TriggerBackup` | 2 | 2 | 0 | 1 | 0 |
| 監査: KMS `UpdateCryptoKey` | 1 | 1 | 0 | 1 | 0 |
| Data Access: KMS（Get・Encrypt・Decrypt） | 4 | **0** | 0 | 0 | 4 |
| `instance_group_manager_events`（TIMEOUT / HEALTHY） | 3 | 3 | 0 | 3 | 3 |
| System Event: `repair.recreateInstance` | 1 | 1 | 0 | 0 | 0 |
| 監査: MIG の更新など | 4 | 4 | 0 | 1 | 0 |

- 東京・大阪のバケットは、条件式どおり（必要なものは全部東京、KMS の Data Access は入らない）。
- Datadog 列は、Pub/Sub から確認のために受け取れた分だけ（受信済みにせずに 1 回取得したので、全件ではない）。0 のものも届いていないとは言えない。

---

## 12. Oracle ADB（No.26）の想定【想定値】

未契約のため、ドキュメントと資料からの想定で包含フィルタに入れた。実際の ADB で確認するまでは全部【想定値】。

| ログ | 想定する条件 | 想定する地域の出どころ | 根拠 |
|---|---|---|---|
| 監査: 作成・削除・更新・フェイルオーバーなど | `log_id("cloudaudit.googleapis.com/activity")`（全部入れているので追加不要） | `protoPayload.resourceName` = `projects/<PJ>/locations/<地域>/autonomousDatabases/<名前>` → `/locations/<地域>` で判定 | 他の Google API（Scheduler・CAS・Backup and DR）と同じ形 |
| Data Access: ウォレットの生成など | `log_id("cloudaudit.googleapis.com/data_access") AND protoPayload.serviceName="oracledatabase.googleapis.com"` | 同上 | 資料 No.4・26 |
| リソースログ（サービスのイベント・メンテナンス） | `resource.type="oracledatabase.googleapis.com/AutonomousDatabase"` | `resource.labels.location` | Google のドキュメント「View resource logs」（Exadata・VM クラスタ・ADB のリソースログがある）。ログ名は未確認 |
| DB 内の監査（Unified Auditing） | Cloud Logging には来ない（OCI 側） | － | 資料 A4 |

- 確認するときに見るもの: リソースログのログ名とラベル（`location` があるか）、Data Guard・メンテナンスを示すフィールド、ウォレットの操作が DATA_READ か DATA_WRITE か（資料 未確認 No.8・13）。
- ラベルに地域が無い形だった場合、大阪の ADB のログが東京に入る。そのときは大阪の条件に `resource.labels.<地域のラベル>` を足す。
