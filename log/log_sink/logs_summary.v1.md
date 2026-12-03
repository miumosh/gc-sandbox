# ログ一覧・星取表・包含フィルタ まとめ（検証結果）

整理資料（非公開。`./.terraform/` に置いた AI 読込用 md。以下「資料」）に載っているログを、検証環境で実際に出して、包含フィルタとシンクで確かめた結果をまとめる。

- 検証環境: `./log-sources`（ログを出す・シンク）、`./scc-project`（SCC）。詳細は各ディレクトリの `RESULTS.md` / `HISTORY.md` / `README.md`
- 実施日: 2026-12-03（UTC 16:10〜17:00。JST 2026-12-04 01:10〜02:00）
- 前提: **東京（asia-northeast1）＝ h（本番）、大阪（asia-northeast2）＝ d（災対）**。同じプロジェクトに同居する
- 命名: `<sys>-<env>-<種別>-<連番>`（検証では `sys = demo`。ステークホルダーの名前を `demo-h-…` に読み替えた）
- 記号: ○ = 全件一致 / △ = 一部だけ（件数を併記）/ × = 1 件も一致しない / － = 対象外・意図どおり入らない / 未 = 未検証

---

## 1. ログ一覧（資料の一覧 No 対応）

| 資料 No | ログ | log_id | resource.type | 地域を表すラベル | 名前の入る場所 | 出すための設定 | 検証 |
|---|---|---|---|---|---|---|---|
| 1 | 監査: Admin Activity | `cloudaudit.googleapis.com/activity` | リソースごと（`gce_instance`、`gce_disk`、`gce_forwarding_rule`、`audited_resource` など） | リソースごとに違う（2 章） | `protoPayload.resourceName` | 不要（常に記録、`_Required`） | ○ |
| 2 | 監査: System Event | `cloudaudit.googleapis.com/system_event` | `gce_instance` | `zone` | `protoPayload.resourceName` | 不要 | ○ `guestTerminate`（VM 内から shutdown）。`hostError` は再現不可 |
| 3 | 監査: Policy Denied | `cloudaudit.googleapis.com/policy` | － | － | － | VPC Service Controls・IAM 拒否ポリシー | 未（出せる構成が無い） |
| 4 | 監査: Data Access | `cloudaudit.googleapis.com/data_access` | `audited_resource`、`gcs_bucket` など | サービスごとに違う（6 章） | `protoPayload.resourceName` | **サービスごとに有効化**（BigQuery など一部を除き既定で無効） | ○ CAS・SCC・GCS・Certificate Manager・OS Login。× Pub/Sub（6 章） |
| 5 | VPC Flow Logs | `compute.googleapis.com/vpc_flows` | `gce_subnetwork` | `location`（リージョン） | `resource.labels.subnetwork_name` | サブネットの `log_config` | ○ |
| 6 | Firewall Rules Logging | `compute.googleapis.com/firewall` | `gce_subnetwork` | `location`（リージョン） | `subnetwork_name`、ルール名は `jsonPayload.rule_details` | ルールの `log_config` | ○ ALLOWED / DENIED |
| 7 | Cloud DNS Query Logs | － | － | － | － | DNS ポリシー | 未（資料で「不要」） |
| 8 | LB リクエストログ（内部 ALB） | `loadbalancing.googleapis.com/requests` | `internal_http_lb_rule` | **`region`**（`location` は無い） | `forwarding_rule_name`、`url_map_name` など | バックエンドサービスの `log_config` | ○ 2xx・503 |
| 8 | ヘルスチェックログ | `compute.googleapis.com/healthchecks` | `gce_instance_group` | **`location` = ゾーン**（`asia-northeast1-a`） | `instance_group_name` | ヘルスチェックの `log_config` | ○（**VM 停止では出ない**。7 章） |
| 9 | VPC Peering（構成変更） | `cloudaudit.googleapis.com/activity` | － | － | － | 不要 | 未（作っていない） |
| 11 | Compute Engine インスタンス | `cloudaudit.googleapis.com/activity` | `gce_instance` | `zone` | `protoPayload.resourceName`（ラベルは `instance_id` だけ） | 不要 | ○ |
| 12 | Persistent Disk | `cloudaudit.googleapis.com/activity` | `gce_disk` | `zone` | `protoPayload.resourceName` | 不要 | ○（OS ディスクはインスタンス作成に含まれ、単独の `disks.insert` は出ない） |
| 13 | Backup and DR ジョブ | `backupdr.googleapis.com/bdr_backup_plan_jobs` | － | － | － | バックアッププラン | 未（保管庫がすぐ消せない） |
| 14 | Cloud Storage | 管理: `activity`、データ: `data_access` | `gcs_bucket` | `location` | `protoPayload.resourceName`（`projects/_/buckets/<名前>/…`） | データは DATA_READ / DATA_WRITE を有効化 | ○ |
| 15 | Pub/Sub | 管理: `activity`、データ: `data_access` | `pubsub_topic`、`pubsub_subscription` | なし | `protoPayload.resourceName` | データは DATA_READ / DATA_WRITE を有効化 | ○ 管理操作。**× Data Access（有効化しても出なかった）** |
| 16 | Log Router（バケット・シンク） | `cloudaudit.googleapis.com/activity` | `audited_resource`（バケット）、`logging_sink`（シンク） | なし（バケットは `resourceName` に `/locations/<地域>/`） | `protoPayload.resourceName` | 不要 | ○ |
| 17 | IAM | `cloudaudit.googleapis.com/activity` | `project`（`SetIamPolicy`）、`service_account`、`audited_resource`（`actAs`） | なし | `protoPayload.resourceName` | 不要 | ○ |
| 18 | SCC 設定変更 | 管理: `activity`、通知設定・ミュート: `data_access` | `audited_resource` | なし（`resourceName` = `projects/<PJ>/locations/global`） | `request.muteConfigId` / `request.configId`（`resourceName` には入らない） | 通知設定・ミュートは DATA_WRITE を有効化 | ○（`../scc-project`） |
| 19 | SCC Findings | （ログではない。9 章） | － | － | － | 通知設定 | 未（Findings 0 件。監視中） |
| 20 | Cloud Monitoring | － | － | － | － | － | 未（資料で「不要」） |
| 21 | MIG | － | － | － | － | － | 未（非マネージド IG のみ。IG の監査ログは ○） |
| 22 | Cloud KMS | － | － | － | － | － | 未（キーリングが削除できない） |
| 23 | Certificate Manager | 管理: `activity`、参照: `data_access`（ADMIN_READ）、期限: `certificatemanager.googleapis.com/certificates_expiry` | `audited_resource` | なし（`resourceName` に `/locations/<地域>/`） | `protoPayload.resourceName` | 参照は ADMIN_READ を有効化 | ○ 管理・参照。期限ログは監視中（19:21 UTC に期限切れ） |
| 24 | Certificate Authority Service | 管理: `activity`、発行: `data_access`（DATA_WRITE） | `audited_resource` | なし（`resourceName` に `/locations/<地域>/`） | `…/caPools/<プール名>/certificates` | 発行は DATA_WRITE を有効化 | ○ |
| 25 | Cloud Scheduler | 実行: `cloudscheduler.googleapis.com/executions`、管理: `activity` | `cloud_scheduler_job`（実行）、`audited_resource`（管理） | 実行は `location`、管理は `resourceName` | `job_id`、`…/jobs/<名前>` | 不要 | ○ INFO / ERROR。h・d とも |
| 26 | Oracle Autonomous AI Database | － | － | － | － | － | 未（契約が必要） |
| （資料外） | VM のゲスト側のログ（GCEGuestAgent、起動スクリプト、OSConfigAgent など） | `GCEGuestAgent` など | `gce_instance` | `zone` | **名前が無い**（`instance_id` だけ） | 不要（自動で出る） | ○ |
| （資料外） | OS Login の Data Access | `cloudaudit.googleapis.com/data_access` | `audited_resource` | なし | － | **設定していないのに出た** | ○ |

---

## 2. 包含フィルタ案

| 案 | 振り分けの考え方 | 条件（h。d は値を置き換える） |
|---|---|---|
| A: 現行パラシ | `location` の完全一致 ＋ 一部のリソース名 | 資料 2.3（`resource.labels.location="asia-northeast1" OR subnetwork_name=… OR resourceName:"/instances/…" …`） |
| B: 名前（資料 7.1 の修正版） | リソースタイプ × 名前の接頭辞 | 資料 7.1 ＋ `/targetHttpProxies/`・`/addresses/`・`/networks/`（検証で漏れが見つかったので追加） |
| **C: 地域（推奨）** | **東京＝h、大阪＝d を利用。ラベル名の違いを全部見る** | 下記 |
| Datadog | 環境では分けず、ログの種類で絞る | 資料 7.4 ＋ SCC の Data Access（5 章） |

案 C（h 用。d は `asia-northeast1` → `asia-northeast2`）:

```
resource.labels.location=~"^asia-northeast1"
OR resource.labels.region="asia-northeast1"
OR resource.labels.zone=~"^asia-northeast1-"
OR protoPayload.resourceName:"/locations/asia-northeast1"
OR protoPayload.resourceName:"/regions/asia-northeast1/"
OR protoPayload.resourceName:"/zones/asia-northeast1-"
```

| 条件 | 拾うもの |
|---|---|
| `location=~"^…"` | リージョン値（Flow Logs、FW ログ、Scheduler 実行、GCS、LB 部品の監査）とゾーン値（ヘルスチェック）の両方 |
| `region=` | 内部 ALB のリクエストログ、転送ルールの監査ログ |
| `zone=~` | VM・ディスクの監査ログ、VM のゲスト側のログ |
| `resourceName:"/locations/…"` | ラベルに地域が無い `audited_resource` 型（Scheduler・Certificate Manager・CAS・ログバケットの監査ログ）。末尾に `/` を付けない（Scheduler の `CreateJob` は `…/locations/asia-northeast1` で終わるものがある） |
| `resourceName:"/regions/…/"`、`"/zones/…-"` | Compute の監査ログ（ラベルを補う保険） |

---

## 3. 星取表①: ログ × 包含フィルタ（実ログでの一致件数）

条件式を実ログに当てた件数（一致 / 全件）。「望ましい宛先」は 5 章の推奨構成での宛先。
集計した時間帯: (a) 16:20:50〜16:31:00、(b) 16:44:00〜16:49:40、(c) 16:42〜16:44。

| ログ | 望ましい宛先 | A 現行 | B 名前 | C 地域 h | C 地域 d | Datadog | 時間帯 |
|---|---|---|---|---|---|---|---|
| LB リクエスト 2xx など | h | **× 0/28** | ○ | ○ | － | －（送らない） | b |
| LB リクエスト 5xx | h ＋ Datadog | **× 0/18** | ○ | ○ | － | ○ 18/18 | b |
| ヘルスチェック 状態遷移（HEALTHY⇔UNHEALTHY） | h ＋ Datadog | **× 0/7** | ○ | ○ | － | ○ 7/7 | b |
| ヘルスチェック UNHEALTHY→UNHEALTHY（起動時など） | h | × 0/2 | ○ | ○ | － | －（送らない） | b |
| VPC Flow Logs | h | ○ 330 | ○ | ○ | － | －（送らない） | b |
| Firewall ALLOWED | h | ○ 304 | ○ | ○ | － | －（送らない） | b |
| Firewall DENIED | h ＋ Datadog | ○ 3 | ○ | ○ | － | ○ 3/3 | b |
| Scheduler 実行 h（INFO / ERROR） | h ＋ Datadog | ○ 10 | ○ | ○ | － | ○ 10/10 | b |
| Scheduler 実行 d | d ＋ Datadog | －（入らない） | －（入らない） | － | ○ 2/2 | ○ 2/2 | b |
| 監査: VM（起動・停止） | h ＋ Datadog | △ 12/13（存在しない VM 宛ての 1 件） | ○ | ○ | － | ○ | b |
| 監査: System Event（`guestTerminate`） | h ＋ Datadog | ○ | ○ | ○ | － | ○ 1/1 | b |
| 監査: ディスク | h ＋ Datadog | ○ 2 | ○ | ○ | － | ○ | a |
| 監査: IG | h ＋ Datadog | **× 0/6** | ○ | ○ | － | ○ | a |
| 監査: LB 部品（転送ルール・URL マップ・BES・HC・プロキシ・アドレス） | h ＋ Datadog | △ 12/16（転送ルールは `region` で漏れる） | ○ 16/16（資料 7.1 原案は 11/16） | ○ 16/16 | － | ○ | a |
| 監査: サブネット | h ＋ Datadog | ○ | ○ | ○ | － | ○ | a |
| 監査: VPC・FW ルール（グローバル） | 共通（`_Required`）＋ Datadog | × | ○ 名前で入る | **× 地域が無い** | － | ○ 4/4 | a, b |
| 監査: Scheduler ジョブ h（作成・実行・再開） | h ＋ Datadog | **× 0/31** | ○ 31/31（`CreateJob` の 1 件目 7 件は × ） | ○ 31/31 ＋ `CreateJob` 1 件目 7/7 | － | ○ | a |
| 監査: Scheduler ジョブ d | d ＋ Datadog | － | － | － | ○（`CreateJob` 1 件目も） | ○ | a, b |
| 監査: Certificate Manager | h ＋ Datadog | **× 0/4** | ○ | ○ | － | ○ | a |
| 監査: CAS（Admin Activity） | h ＋ Datadog | **× 0/6** | ○ | ○ | － | ○ | a |
| Data Access: CAS 証明書発行（DATA_WRITE） | h ＋ Datadog | **× 0/1** | ○ | ○ | － | ○ 1/1 | b |
| Data Access: Certificate Manager 参照（ADMIN_READ） | h（30 日でよい） | × 0/2 | △ 1/2（`List` は親の場所だけ） | ○ 2/2 | － | －（送らない） | b |
| Data Access: GCS（DATA_READ / WRITE） | h（30 日でよい） | ○ 10（`location`） | **× 0/10**（`/buckets/` の条件が無い） | ○ 10/10 | － | －（送らない） | b |
| Data Access: OS Login（自動） | h（30 日でよい） | ○ 6 | ○ 6 | ○ 6 | － | － | b |
| Data Access: SCC（DATA_WRITE） | 共通 ＋ Datadog | × | × | × | － | ○ 1/1 | b |
| 監査: SCC 設定変更 | 共通 ＋ Datadog | × | × | × | － | ○ 1/1 | b |
| 監査: ログバケット作成 | 各環境 ＋ Datadog | × | × | ○ 1/1（h）、d も 1/1 | ○ | ○ | c |
| 監査: シンク・Pub/Sub・IAM・プロジェクト IAM | 共通（`_Required`）＋ Datadog | × | × | × | × | ○ 全件 | a, c |
| VM のゲスト側のログ（約 300 件 / 6 分） | h（30 日でよい） | **× 0/307** | **× 0/307**（名前が無い） | ○ 307/307 | － | － | b |
| 合計（時間帯 b） | | 676/1064 | 738/1064 | 1052/1064 | 4 | 74 | b |

読み取れること:

- **A（現行）** は、資料の指摘どおり LB・ヘルスチェック・IG・Scheduler の監査・Certificate Manager・CAS を取りこぼす。入っているのは `location` がリージョン値のもの（Flow Logs、FW ログ、Scheduler 実行、GCS）と一部の名前条件だけ。
- **B（名前）** は、資料 7.1 の原案だと LB のプロキシ・アドレスと VPC が漏れた（修正版で解消）。修正版でも、**名前を持たないログ**（VM のゲスト側、GCS のデータアクセス、Certificate Manager の `List`、Scheduler の `CreateJob` の 1 件目）は拾えない。条件はリソースの種類が増えるたびに足す必要がある。
- **C（地域）** は、地域ラベルか `resourceName` に地域があるログはすべて h / d に分かれた（時間帯 b で 1052/1064。残り 12 件はグローバル・プロジェクト共通のもの）。条件は 6 行で、リソースの種類が増えても変えなくてよい。
- グローバル（VPC・FW ルール）とプロジェクト共通（IAM・シンク・Pub/Sub・SCC）は、C では環境に入らない。資料 6 章の「プロジェクト共通は `_Required` / `_Default` ＋ Datadog」と一致する。

---

## 4. 星取表②: 実際のシンクでの確認（条件式と実際の宛先の一致）

`demo-h-log-bucket-sink`（案 C h → 東京のバケット）、`demo-d-log-bucket-sink`（案 C d → 大阪のバケット）、`demo-datadog-logs-sink`（Datadog 条件 → Pub/Sub）を作り、実際に届いたログを数えた。

| 確認 | 結果 |
|---|---|
| 条件式の一致件数と、実際に h バケットに届いた件数（16:47:00〜16:49:40、648 件） | **完全一致**（645 = 645。残り 3 件はグローバル・共通） |
| 同じく Pub/Sub（Datadog）に届いた件数 | **完全一致**（13 = 13） |
| d バケット | d の Scheduler 実行ログ・監査ログが届いた（16:52）。h のログは 1 件も入らない |
| シンクが有効になるまで | **作成から約 4〜5 分**（16:42 作成 → 16:47 から全件届く。16:44〜16:46 は一部だけ） |
| Pub/Sub 宛てシンクの書き込み ID | プロジェクトの Logging サービスエージェント（`service-<番号>@gcp-sa-logging…`）。**未作成だったので明示的に作る必要があった**（`log-sources/RESULTS.md` 4 章） |
| 組織のドメイン制限 | サービスエージェントへの Publisher 付与は拒否されなかった |

---

## 5. 推奨構成とその星取表

### 5.1 組み合わせの比較

| 組み合わせ | シンプルさ | 不整合（取りこぼし・混入） | 評価 |
|---|---|---|---|
| A 現行 | △ 条件 8 行だが意味が混在 | × LB・HC・IG・Scheduler 監査・CM・CAS を取りこぼす。アラートのログスコープが空振りする | 不可 |
| B 名前（修正版） | × 条件 20 行以上。リソースの種類が増えるたびに追加 | △ 名前を持たないログが入らない | 可（システムが同じプロジェクトに複数ある場合） |
| **C 地域** | **○ 条件 6 行。h と d は値だけ違う** | **○ 地域を持つログは全部入る。共通ログは入らない（意図どおり）** | **推奨**（東京＝h、大阪＝d が崩れない限り） |
| C ＋ 名前（AND） | △ | ○ | 同じプロジェクトに **別システム** があり、東京のリソースを分けたい場合だけ |
| Datadog（環境で分けない） | ○ | ○ 送るべきものは全部入った（時間帯 b で 74 件） | 推奨 |

### 5.2 推奨構成

| 置き場所 | 包含フィルタ | 中身 |
|---|---|---|
| `_Required`（変更不可） | 既定 | Admin Activity・System Event（全部。共通ログもここで 400 日） |
| `_Default` | 既定（必要なら下の除外） | 上以外の全部。h / d に入らない共通ログ（IAM の Data Access、SCC の Data Access など） |
| h バケット（東京） | 案 C h | 地域が東京のログ全部 |
| d バケット（大阪） | 案 C d | 地域が大阪のログ全部 |
| Datadog（Pub/Sub、プロジェクトで 1 本） | Datadog 条件（2 章、資料 7.4 ＋ SCC Data Access） | アラート元と監査証跡 |
| `_Default` の除外（任意） | 案 C h OR 案 C d | 環境別バケットと二重に取り込まない（今回は未適用。`enable_default_exclusion`） |

### 5.3 推奨構成での星取表（ログ × 置き場所）

○ = 入る / － = 入らない

| ログ | _Required | _Default | h / d バケット | Datadog |
|---|---|---|---|---|
| Admin Activity（環境のリソース） | ○ | － | ○（地域で） | ○ |
| Admin Activity（共通: IAM・シンク・Pub/Sub・VPC・FW ルール・SCC） | ○ | － | － | ○ |
| System Event | ○ | － | ○ | ○ |
| Data Access: CAS 発行・SCC | － | ○（除外を入れると CAS は － ） | CAS は ○、SCC は － | ○ |
| Data Access: GCS・Certificate Manager 参照・OS Login | － | ○ | ○ | － |
| LB リクエスト | － | ○ | ○ | 4xx / 5xx だけ |
| ヘルスチェック | － | ○ | ○ | 状態遷移だけ |
| VPC Flow Logs | － | ○ | ○ | － |
| Firewall | － | ○ | ○ | DENIED だけ |
| Scheduler 実行 | － | ○ | ○ | ○ |
| Certificate Manager 期限 | － | ○ | 未（監視中） | ○（条件には入れてある） |
| VM のゲスト側のログ | － | ○ | ○ | － |

※ `_Default` 列は除外を入れない場合。除外を入れると、h / d に入るものは `_Default` から外れる。

---

## 6. Data Access 監査ログの整理

| サービス | 種類 | 記録された操作（検証） | 有効化 | 地域で振り分けられるか | 注意点 |
|---|---|---|---|---|---|
| Certificate Authority Service | DATA_WRITE | `CreateCertificate`（1 件 / 発行） | 必要（実施） | ○ `resourceName` = `…/locations/<地域>/caPools/<名前>/certificates` | 発行の証跡は Data Access にしか残らない（資料 7.5 どおり） |
| Security Command Center | DATA_WRITE | `CreateNotificationConfig`、`UpdateNotificationConfig` | 必要（実施） | × `locations/global`。共通扱い | ミュート・状態変更・通知設定はここ。Datadog 条件に `securitycenter` を足す |
| Certificate Manager | ADMIN_READ | `GetCertificate`、`ListCertificates` | 必要（実施） | ○ | **資料 B4 を実ログで確認**: Certificate Manager の `CreateCertificate` は **Admin Activity**（NOTICE）で、Data Access の DATA_WRITE ではない。参照は ADMIN_READ |
| Cloud Storage | DATA_READ / DATA_WRITE | 1 回のアップロード・読み取り・一覧・削除（コマンド 4 回）で **10 件**（`objects.get`・`list`・`create`・`delete`、`buckets.getStorageLayout`） | 必要（実施） | ○ `resource.labels.location` | 1 操作で複数件出るので量が増えやすい。`authorizationInfo` に `permissionType` が入らない（`permission` で判定する） |
| Pub/Sub | DATA_READ / DATA_WRITE | **有効化しても、publish / pull で 1 件も出なかった**（16:49・16:51 に実施。16:55 時点） | 実施 | － | 資料 B9（転送トピックの publish・pull がログになり、Datadog に送られてループ）は **この検証では起きなかった**。publish / pull が Data Access の対象か【要確認】。いずれにせよ Datadog 条件は Data Access をサービスで絞っているのでループしない |
| OS Login | （種類なし） | `ListLoginProfiles`（VM のゲストエージェントが呼ぶ。約 1 件 / 分 / 台） | **不要（設定していないのに出た）** | × 地域なし | `_Default` に入り課金対象。量は小さい |
| Cloud KMS | DATA_READ / WRITE | － | 未 | － | 資料どおり Encrypt / Decrypt が大量に出る想定 |
| Oracle ADB | DATA_READ / WRITE | － | 未 | － | 資料 12 章 No.13 |

共通の注意点:

- 設定はプロジェクトの IAM ポリシーの `auditConfigs` で、**サービス単位**。Terraform の `google_project_iam_audit_config` はサービス単位で上書きするので、別のディレクトリで同じサービスを管理しないこと（この検証では privateca・pubsub・storage・certificatemanager を `log-sources`、securitycenter を `scc-project` で管理）。
- 設定の反映には数分かかった（GCS は約 5 分後には出ていた）。
- Data Access は `_Default` に入り **取り込みが課金対象**（50 GiB / 月まで無料）。ADMIN_READ・DATA_READ は閲覧や自動処理でも出るので、有効にするサービスは絞る。
- 組織レベルで有効にすると子プロジェクトで無効にできない（資料 10.1）。

---

## 7. 想定と違ったこと・注意点

| # | 内容 | 影響 |
|---|---|---|
| 1 | **Scheduler で VM を停止しても、ヘルスチェックの UNHEALTHY 遷移ログは出ない**（停止した VM はヘルスチェックの対象から外れる） | 資料のヘルスチェックのアラートは「VM 停止」を検知できない。VM 停止は監査ログ（`compute.instances.stop`）で検知する。遷移ログはファイアウォールを無効にしたとき（VM は動いているが応答しない）に出た |
| 2 | 2 台とも停止すると、内部 ALB は 503 を返した | LB 5xx のアラートは「全台停止」で反応する |
| 3 | Scheduler の `CreateJob` は 1 回で監査ログが 2 件。1 件目は `resourceName` にジョブ名が無い（親の場所だけ） | 名前ベースでは 1 件目が漏れる。地域ベースなら拾える |
| 4 | シンクは作成から約 4〜5 分たってから振り分けを始めた | 切り替え直後のログは新しいバケットに入らない |
| 5 | Pub/Sub 宛てのシンクは、Logging のサービスエージェントを先に作る必要があった | 新しいプロジェクトの Terraform に手順を入れる |
| 6 | 現行の `location="asia-northeast1"` は「東京にあるもの」を拾うので、h の振り分けとしては方向は正しい | ただしラベル名の違い（`region`・`zone`・ゾーン値）で多くが漏れる。案 C はそれを補ったもの |
| 7 | VM のゲスト側のログは名前を持たず、量が多い（3 台で約 300 件 / 6 分） | 名前ベースでは振り分けられない。地域ベースなら h に入る |
| 8 | OS Login の Data Access ログは設定しなくても出る | 小さいが `_Default` の課金対象 |

---

## 8. Firewall Rules Logging（メタデータすべて: `INCLUDE_ALL_METADATA`）の中身

ルールの `log_config { metadata = "INCLUDE_ALL_METADATA" }` で出たログを 2 件確認した（サンプル: `log-sources/samples/firewall-denied.json`、`firewall-allowed.json`）。

| # | disposition | 通信 | 当たったルール |
|---|---|---|---|
| 1 | DENIED | `demo-h-batch-01`（10.10.0.21）→ `demo-h-web-01`（10.10.0.11）:8080/TCP | `demo-h-fw-deny-8080`（優先度 900、DENY） |
| 2 | ALLOWED | ヘルスチェックのプローブ（35.191.x.x）→ `demo-h-web-02`（10.10.0.12）:80/TCP | `demo-h-fw-allow-health-check`（優先度 1000、ALLOW） |

### 8.1 フィールド

| フィールド | #1 DENIED | #2 ALLOWED | 内容 |
|---|---|---|---|
| `resource.type` / `resource.labels` | `gce_subnetwork`、`location`、`subnetwork_name`、`subnetwork_id`、`project_id` | 同じ | **受信側 VM のサブネット**。地域は `location`（リージョン） |
| `jsonPayload.disposition` | `DENIED` | `ALLOWED` | 許可・拒否 |
| `jsonPayload.connection` | `src_ip`、`src_port`、`dest_ip`、`dest_port`、`protocol`（6 = TCP） | 同じ | 5 タプル |
| `jsonPayload.instance` | `vm_name`、`zone`、`region`、`project_id`（受信側 `demo-h-web-01`） | 同じ（`demo-h-web-02`） | **ルールが適用された VM**。VM 名が入る |
| `jsonPayload.vpc` | `vpc_name`、`subnetwork_name`、`project_id` | 同じ | 適用された VM の VPC |
| `jsonPayload.remote_instance` | `vm_name`、`zone`、`region`（送信側 `demo-h-batch-01`） | **無い** | 相手が同じ組織の VM のときだけ入る。ヘルスチェックのプローブ（Google の範囲）には無い |
| `jsonPayload.remote_vpc` | `vpc_name`、`subnetwork_name` | **無い** | 同上 |
| `jsonPayload.rule_details` | `reference`（`network:demo-h-vpc/firewall:demo-h-fw-deny-8080`）、`action`、`direction`、`priority`、`source_range`、`target_tag`、`ip_port_info` | 同じ（`allow-health-check`） | **ルール名は `reference` に入る** |
| 外部の相手の国・ASN（`remote_location` など） | 無い | 無い | 今回は相手が内部・Google の範囲のため出ていない |
| 時刻 | `timestamp` と `receiveTimestamp` の差 約 3.4 秒 | 約 1.8 秒 | |

### 8.2 フィルタへの影響

- 地域（案 C）では `resource.labels.location` で振り分けられる（3 章のとおり全件 h に入った）。
- 名前で振り分けるなら、ルール名は `jsonPayload.rule_details.reference`、VM 名は `jsonPayload.instance.vm_name` を使える（例: `jsonPayload.rule_details.reference:"firewall:demo-h-"`）。`resource.labels` にはルール名も VM 名も無い。
- Datadog に DENIED だけ送る条件 `log_id("compute.googleapis.com/firewall") AND jsonPayload.disposition="DENIED"` は、#1 に一致（3 章・4 章で実際に届いた）。
- ALLOWED はヘルスチェックのプローブ（5 秒ごと × 台数）でも出るので量が多い（時間帯 b で ALLOWED 304 件、DENIED 3 件）。ALLOWED まで残すかは保持先・期間で決める（資料 K6 は「Datadog には DENIED のみ」）。
- `INCLUDE_ALL_METADATA` と `EXCLUDE_ALL_METADATA` の違い（何が落ちるか）は未比較。

---

## 9. SCC の Findings がログではない理由と、出す方法

- **Findings は SCC の中に保存される「レコード（API のリソース）」で、Cloud Logging のログエントリではない。** SCC は各検出サービス（脆弱性評価、Security Health Analytics、Event Threat Detection など）の結果を Findings として持ち、状態（ACTIVE / INACTIVE）、ミュート、重要度などを更新していく。ログのように 1 回書いて終わりではない。
- 一方、SCC への **操作**（設定変更・ミュート・通知設定の変更）は API 呼び出しなので、Cloud Audit Logs に出る（1 章 No.18、`../scc-project`）。
- Findings を外に出すには、別の構成が必要:

| 方法 | 有効化のレベル | 宛先 | この検証 |
|---|---|---|---|
| 継続エクスポート: Pub/Sub 通知（`NotificationConfig`） | プロジェクトでも可 | Pub/Sub → Datadog など | **作成済み**（`demo-h-scc-notify-01` → `demo-h-scc-findings`）。Findings 0 件のため届くかは未確認 |
| 継続エクスポート: Cloud Logging | **組織レベル（Premium）のみ**（ドキュメント） | Cloud Logging（`resource.type="threat_detector"`）。対象は Event / Container Threat Detection の Findings | 不可（プロジェクトレベル、Standard） |
| BigQuery エクスポート | ドキュメント参照 | BigQuery | 未 |

- Datadog に Findings を送るなら、Pub/Sub 通知が素直（Logging のシンクを通らない）。資料 7.4 の `<SCC Findingsのログ名>` は、プロジェクトレベル・Standard の構成ではログが存在しないので、Pub/Sub 通知に置き換える。

---

## 10. 未検証・これから

| 項目 | 状態 |
|---|---|
| Certificate Manager の有効期限ログ（`certificates_expiry`） | `demo-h-cert-02` が 19:20:58 UTC に期限切れ。監視中 |
| SCC Findings（Pub/Sub 通知） | 0 件。監視中 |
| `_Default` の除外（資料 7.3） | 未適用（`enable_default_exclusion = true` で確認できる） |
| Pub/Sub の Data Access が出ない理由 | 要確認（ドキュメント） |
| Policy Denied、Peering、Backup and DR、MIG、KMS、ADB、DNS、Monitoring | 構成を作っていない（1 章） |
| 組織レベルの集約シンク・SCC の組織レベル | 組織の権限が必要 |
