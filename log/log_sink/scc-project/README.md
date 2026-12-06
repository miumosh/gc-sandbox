# scc-project: SCC（プロジェクトレベル）のログは Cloud Logging に出るか

整理資料の一覧 No.18（SCC 設定変更）・No.19（SCC Findings）について、プロジェクトレベルで何が Cloud Logging に出て、何に追加の設定が必要かを確かめる。
組織（Cloud Identity Free）に入れた検証用プロジェクトで、**プロジェクトのオーナー（組織の権限は無いユーザー）** として作業した。

- apply: 2026-12-03 16:14〜16:17 UTC。**2026-12-04 16:39 UTC に destroy 済み**
- 料金: ほぼ 0（SCC Premium は有効にしていない。Pub/Sub トピック 1・サブスクリプション 1、監査ログ数件）

---

## 1. 作ったもの

| リソース | 名前 | 目的 |
|---|---|---|
| API | `securitycenter`、`securitycentermanagement`、`pubsub`（＋手動で `cloudresourcemanager`、`serviceusage`。5 章） | |
| 監査ログ設定 | `securitycenter.googleapis.com` の **DATA_WRITE** | ミュート・状態変更・通知設定の変更を記録する |
| Pub/Sub | `demo-h-scc-findings`、サブスクリプション `demo-h-scc-findings-sub` | Findings の通知先 |
| 通知設定 | `demo-h-scc-notify-01`（フィルタ `state="ACTIVE"`） | Findings を Pub/Sub に流す |
| ミュートルール | `demo-h-scc-mute-01`（`category="OPEN_TELNET_PORT"`、STATIC） | 設定変更の監査ログを出す |

---

## 2. 確認した SCC の状態（apply 前）

`gcloud scc manage services list --parent=projects/<PJ>` の結果。すべて `INHERITED`（組織の設定を引き継ぎ）。

| サービス | 状態 |
|---|---|
| `GCE_VULNERABILITY_ASSESSMENT`、`ARTIFACT_ANALYSIS` | ENABLED（更新日時は組織を作った時刻） |
| `SECURITY_HEALTH_ANALYTICS`、`EVENT_THREAT_DETECTION`、`VM_THREAT_DETECTION`、`CONTAINER_THREAT_DETECTION`、`WEB_SECURITY_SCANNER` ほか | DISABLED |

- プロジェクトの SCC API（Findings・ミュートルール・通知設定の一覧）は呼べた。Findings は 0 件。
- 組織を作ったときに、組織レベルで新しい Standard ティアが自動で有効になったと推測している。組織側の状態は、組織の権限が無いので見られない【要確認】。
- 公式ドキュメント（検索結果の要約）によると、組織で Standard が有効な場合、プロジェクトで有効にできるのは Premium だけ（30 日の無料試用のあと従量課金）。

---

## 3. 結果: Cloud Logging に出たログ

| 操作 | logName | methodName | permissionType | severity | 追加設定 |
|---|---|---|---|---|---|
| ミュートルールの作成 | `projects/<PJ>/logs/cloudaudit.googleapis.com%2Factivity` | `google.cloud.securitycenter.v2.SecurityCenter.CreateMuteConfig` | ADMIN_WRITE | NOTICE | **不要**（Admin Activity。`_Required` に入る） |
| 通知設定の作成 | `projects/<PJ>/logs/cloudaudit.googleapis.com%2Fdata_access` | `google.cloud.securitycenter.v2.SecurityCenter.CreateNotificationConfig` | **DATA_WRITE** | INFO | **必要**（`securitycenter` の DATA_WRITE を有効にしたので記録された。`_Default` に入る） |
| SCC の参照（`scc manage services list`、`findings list` など） | 出ていない | － | ADMIN_READ / DATA_READ | － | 有効化していないので出ない（想定どおり） |

共通の項目:

- `resource.type="audited_resource"`、ラベルは `service`・`method`・`project_id` だけ（**地域も環境も無い**）
- `protoPayload.resourceName` は **`projects/<PJ>/locations/global`**（親の場所）。**ミュートルール名・通知設定名は入らない**
- 名前は `protoPayload.request.muteConfigId` / `protoPayload.request.configId`、`protoPayload.response.name` に入る
- logName は **プロジェクト**（`projects/<PJ>/logs/...`）に書かれた。プロジェクトレベルの操作なので、組織には書かれない（組織レベルの操作の場合は未確認）

→ フィルタへの影響:

- 整理資料 7.1 の書き方（`protoPayload.resourceName:"/<種別>/<名前の接頭辞>"`）では、**SCC の操作を名前で振り分けられない**。SCC はプロジェクト共通として扱い、`protoPayload.serviceName="securitycenter.googleapis.com"` で拾うのが妥当（整理資料 6章の「_Required＋Datadog」と一致）。
- Datadog 転送シンク（整理資料 7.4）は `log_id("cloudaudit.googleapis.com/activity")` 全体を送るので、ミュートルールの変更は追加設定なしで入る。**通知設定の変更・検出結果のミュート・状態変更は Data Access** なので、7.4 の Data Access の条件（現在は `privateca`・`oracledatabase` だけ）に `securitycenter.googleapis.com` を足す必要がある。

---

## 4. 結果: 通知設定とドメイン制限

- 通知設定を作ると、トピックに **`service-org-<組織ID>@gcp-sa-scc-notification.iam.gserviceaccount.com`** へ `roles/securitycenter.notificationServiceAgent` が自動で付与された。
- プロジェクトレベルの通知設定でも、サービスエージェントは **組織単位のもの**（`service-org-...`）だった。
- 組織のドメイン制限（`iam.allowedPolicyMemberDomains` = 自組織の顧客 ID だけ）があっても、この付与は **拒否されなかった**。

---

## 5. ハマったこと

| 事象 | 原因・対処 |
|---|---|
| `Error 403: ... The securitycenter.googleapis.com API requires a quota project`（reason は `SERVICE_DISABLED` だが、consumer は別のプロジェクト） | ユーザーの認証情報で SCC API を呼ぶと quota project が必須。provider に `user_project_override = true`、`billing_project = <PJ>` を指定した |
| 上の対処のあと `Cloud Resource Manager API has not been used in project ...` | quota project を指定すると、プロジェクトの IAM・サービスの操作もそのプロジェクトの API として呼ばれる。`cloudresourcemanager`・`serviceusage` を有効にした（無料） |

---

## 6. まだ確かめていないこと

| 項目 | 状態・方法 |
|---|---|
| Findings が Pub/Sub に届くか | Findings が 0 件のため未確認。`../log-sources` を apply して VM を作ると、`GCE_VULNERABILITY_ASSESSMENT` の Findings が出る可能性がある |
| Findings を Cloud Logging に出せるか | ドキュメントでは「Logging への継続エクスポート」は **組織レベルの有効化（Premium）** が前提で、Event Threat Detection・Container Threat Detection の Findings が対象（`resource.type="threat_detector"`）。プロジェクトレベルでは使えない見込み |
| 検出結果のミュート・状態変更（`SetMute`、`SetFindingState`） | Findings が出てから試す（DATA_WRITE の想定） |
| ミュートルール・通知設定の更新・削除 | destroy 時に `DeleteMuteConfig`（Admin Activity）、`DeleteNotificationConfig`（Data Access）が出るかを見る |
| 組織レベルの操作のログの書き先 | 組織の権限が必要（組織のドメインユーザーで実施） |

---

## 7. 片付け

```sh
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform destroy
```

- destroy すると `securitycenter` の DATA_WRITE 設定も消える。
- 手動で有効にした `securitycenter`・`securitycentermanagement`・`cloudresourcemanager`・`serviceusage` の API は残る（無料）。

---

## 8. 追加の結果（2026-12-04）

| 項目 | 結果 |
|---|---|
| Findings | 12/04 07:13 UTC に 48 件（Security Health Analytics と思われる `MISCONFIGURATION`。`OPEN_RDP_PORT`・`OPEN_SSH_PORT` は Compute API 有効化で自動作成された `default` VPC の既定ルール） |
| Pub/Sub 通知 | **届いた**（Findings 作成の約 4 秒後）。中身は `finding`・`resource`・`notificationConfigName` |
| Cloud Logging | Findings の作成はログに **出ない** |
| 検出結果のミュート（`set-mute`） | 反映されたが、**プロジェクトの監査ログには出なかった**。検出結果は `organizations/<組織>/sources/...` の下にあるので、組織の監査ログに出ている可能性（組織の権限が無く未確認） |
| 削除 | `DeleteMuteConfig`（Admin Activity）、`DeleteNotificationConfig`（Data Access、DATA_WRITE）がプロジェクトに出た |
| destroy | 2026-12-04 16:39 UTC に完了（8 リソース） |
