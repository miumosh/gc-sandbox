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

| 資料 No | ログ | log_id | 地域 / 共通 | 必要 | h | d | Datadog | `_Required` | `_Default` | 検証 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 監査: Admin Activity（環境のリソース） | `cloudaudit.googleapis.com/activity` | 地域 | ○ | ○（東京） | ○（大阪） | ○ | ○ | － | ○ |
| 1, 9, 16, 17 | 監査: Admin Activity（共通: IAM・Resource Manager・VPC・FW ルール・Peering・シンク・Pub/Sub） | 同上 | **共通** | ○ | **○** | － | ○ | ○ | － | ○（Peering は未） |
| 2 | 監査: System Event | `cloudaudit.googleapis.com/system_event` | 地域 | ○ | ○ | ○ | ○ | ○ | － | ○ `guestTerminate` |
| 3 | 監査: Policy Denied | `cloudaudit.googleapis.com/policy` | 共通の想定 | ○ | ○ | － | ○ | － | 除外しなければ ○ | 未 |
| 4, 24 | Data Access: CAS（証明書発行 DATA_WRITE） | `cloudaudit.googleapis.com/data_access` | 地域 | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | ○ |
| 4, 18 | Data Access: SCC（通知設定・ミュート DATA_WRITE） | 同上 | **共通** | ○ | **○** | － | ○ | － | 除外しなければ ○ | ○ |
| 4, 26 | Data Access: Oracle ADB | 同上 | 地域の想定 | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | 未 |
| 4 | Data Access: その他（GCS・Certificate Manager 参照・OS Login・Pub/Sub の Get・Service Provisioning） | 同上 | － | **×** | × | × | × | － | ○ | ○（外れることを確認） |
| 5 | VPC Flow Logs | `compute.googleapis.com/vpc_flows` | 地域 | ○ | ○ | ○ | × | － | 除外しなければ ○ | ○ |
| 6 | Firewall Rules Logging | `compute.googleapis.com/firewall` | 地域 | ○ | ○ | ○ | DENIED のみ | － | 除外しなければ ○ | ○ |
| 7 | Cloud DNS Query Logs | － | － | ×（資料で不要） | × | × | × | － | － | 未 |
| 8 | LB リクエストログ | `loadbalancing.googleapis.com/requests` | 地域 | ○ | ○ | ○ | 4xx / 5xx のみ | － | 除外しなければ ○ | ○ |
| 8 | ヘルスチェックログ | `compute.googleapis.com/healthchecks` | 地域 | ○ | ○ | ○ | 状態遷移のみ | － | 除外しなければ ○ | ○ |
| 13 | Backup and DR ジョブ | `backupdr.googleapis.com/bdr_backup_plan_jobs` | 地域の想定 | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | 未 |
| 14 | Cloud Storage（管理） | `activity` | 地域 | ○ | ○ | ○ | ○ | ○ | － | ○ |
| 18 | SCC 設定変更 | `activity` | **共通** | ○ | **○** | － | ○ | ○ | － | ○ |
| 19 | SCC Findings | （ログではない） | － | － | 入れられない（Pub/Sub 通知） | － | Pub/Sub 通知で別送 | － | － | 未（0 件） |
| 20 | Cloud Monitoring | － | － | ×（資料で不要） | × | × | × | － | － | 未 |
| 23 | Certificate Manager 期限ログ | `certificatemanager.googleapis.com/certificates_expiry` | 地域の想定 | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | 未（監視中） |
| 25 | Scheduler 実行ログ | `cloudscheduler.googleapis.com/executions` | 地域 | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | ○ |
| 26 | Oracle ADB リソースログ | `resource.type="oracledatabase.googleapis.com/AutonomousDatabase"` | 地域の想定 | ○ | ○ | ○ | ○ | － | 除外しなければ ○ | 未 |
| （資料外） | VM のゲスト側のログ（GCEGuestAgent、起動スクリプト、OSConfigAgent、shielded_vm_integrity など） | 各種 | 地域 | **×** | × | × | × | － | ○ | ○（外れることを確認） |

- `_Default` 列の「除外しなければ ○」: `_Default` に h・d と同じ条件の除外を入れると、h・d に入るログは `_Default` に入らなくなる（二重取り込みを防ぐ。資料 7.3）。
- `_Required` に入るログ（Admin Activity・System Event）は h・d にもコピーされる。量は小さい（資料 9 章 No.6）。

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
  -- (1) 監査ログ（資料 No.1〜3、9、11、12、14〜18、21〜25）
  log_id("cloudaudit.googleapis.com/activity")
  OR log_id("cloudaudit.googleapis.com/system_event")
  OR log_id("cloudaudit.googleapis.com/policy")
  -- (2) Data Access は証跡として必要なサービスだけ（CAS の証明書発行・SCC・Oracle ADB）
  OR (
    log_id("cloudaudit.googleapis.com/data_access")
    AND protoPayload.serviceName=("privateca.googleapis.com" OR "securitycenter.googleapis.com" OR "oracledatabase.googleapis.com")
  )
  -- (3) サービスのログ（資料 No.5、6、8、13、23、25、26）
  OR log_id("compute.googleapis.com/vpc_flows")
  OR log_id("compute.googleapis.com/firewall")
  OR log_id("loadbalancing.googleapis.com/requests")
  OR log_id("compute.googleapis.com/healthchecks")
  OR log_id("cloudscheduler.googleapis.com/executions")
  OR log_id("certificatemanager.googleapis.com/certificates_expiry")
  OR log_id("backupdr.googleapis.com/bdr_backup_plan_jobs")
  OR resource.type="oracledatabase.googleapis.com/AutonomousDatabase"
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
  -- (1) 監査ログ（資料 No.1〜3、9、11、12、14〜18、21〜25）
  log_id("cloudaudit.googleapis.com/activity")
  OR log_id("cloudaudit.googleapis.com/system_event")
  OR log_id("cloudaudit.googleapis.com/policy")
  -- (2) Data Access は証跡として必要なサービスだけ（CAS の証明書発行・SCC・Oracle ADB）
  OR (
    log_id("cloudaudit.googleapis.com/data_access")
    AND protoPayload.serviceName=("privateca.googleapis.com" OR "securitycenter.googleapis.com" OR "oracledatabase.googleapis.com")
  )
  -- (3) サービスのログ（資料 No.5、6、8、13、23、25、26）
  OR log_id("compute.googleapis.com/vpc_flows")
  OR log_id("compute.googleapis.com/firewall")
  OR log_id("loadbalancing.googleapis.com/requests")
  OR log_id("compute.googleapis.com/healthchecks")
  OR log_id("cloudscheduler.googleapis.com/executions")
  OR log_id("certificatemanager.googleapis.com/certificates_expiry")
  OR log_id("backupdr.googleapis.com/bdr_backup_plan_jobs")
  OR resource.type="oracledatabase.googleapis.com/AutonomousDatabase"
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
| `<sys>-datadog-logs-sink` | `pubsub.googleapis.com/projects/<PJ>/topics/<sys>-datadog-logs` | v1 と同じ（`logs_summary.md` 2 章。資料 7.4 ＋ SCC の Data Access） |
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

## 9. 未検証

| 項目 | 状態 |
|---|---|
| v2 フィルタの実シンクでの確認 | 済み（5 章） |
| Certificate Manager の期限ログ | **出なかった**。`demo-h-cert-02` は 19:20:58 UTC に期限切れになったが、23:20 UTC 時点でも `certificates_expiry` のログは 0 件。出る条件（期限の何日前か、LB などで使われている証明書だけか、など）は【要確認】 |
| SCC Findings の Pub/Sub 通知 | 23:20 UTC 時点でも Findings 0 件・Pub/Sub 0 件（VM 作成から約 7 時間）。組織から引き継いだ検出サービス（GCE 脆弱性評価など）だけでは出なかった |
| Datadog（Pub/Sub）に IAM・SCC の監査ログが届くか（v2 反映後） | 確認スクリプトの誤りで未確認（5.1） |
| `_Default` の除外 | 未適用 |
| Policy Denied、Peering、Backup and DR、MIG、KMS、ADB | 構成を作っていない |
