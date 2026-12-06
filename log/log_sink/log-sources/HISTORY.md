# log-sources / scc-project 作業履歴

時刻は UTC（JST は +9 時間）。

| 時刻 | 作業 | 結果 |
|---|---|---|
| 2026-12-03 | Terraform 作成（log-sources）。命名を `demo-<env>-...` に変更、d は Scheduler 1 本だけに | plan 50 リソース |
| 2026-12-03 | プロジェクトを組織に移動（ユーザー作業） | 既定の組織ポリシー（ドメイン制限など）が効く |
| 16:10 頃 | `securitycenter`・`securitycentermanagement` API を有効化（gcloud） | SCC は組織から継承。有効なのは GCE 脆弱性評価・Artifact Analysis だけ |
| 16:14 | scc-project apply（1 回目） | mute config が 403（quota project が必要） |
| 16:15 | provider に `user_project_override`・`billing_project` を追加して再 apply | Resource Manager API 未有効で失敗 |
| 16:16 | `cloudresourcemanager`・`serviceusage` API を有効化して再 apply | 成功（8 リソース）。CreateMuteConfig（Admin Activity）、CreateNotificationConfig（Data Access）を確認 |
| 16:20:50 | log-sources apply | 成功（50 リソース） |
| 16:23:27 | CAS で証明書を 1 枚発行（gcloud、有効期間 1 日） | Data Access（DATA_WRITE）を確認 |
| 16:23:35 | Scheduler 手動実行: `demo-d-job-probe-01`、`demo-h-job-notfound-start` | d は INFO、notfound は ERROR |
| 16:24:38 | `demo-h-job-web-01-stop`、`web-02-stop` を実行 | 約 50 秒で TERMINATED。LB が 503 を返し始める |
| 16:27:15 | `web-01-start`、`web-02-start` を実行 | 16:28:05 に 2 台とも HEALTHY。VM 停止では UNHEALTHY 遷移ログは出なかった |
| 16:28:23〜16:29:14 | ファイアウォール `demo-h-fw-allow-health-check` を 40 秒無効化して戻す（gcloud） | 16:28:39 / 41 に `HEALTHY→UNHEALTHY(TIMEOUT)`、16:29:19 / 21 に `→HEALTHY` |
| 16:30 頃 | 現行フィルタ・修正案フィルタを実ログに当てて件数を比較 | RESULTS.md 2 章 |
| 16:33 | SCC Findings・Pub/Sub を確認 | 0 件。証明書の期限切れと合わせてバックグラウンドで監視開始（最大 4 時間） |
| 16:40 頃 | 地域ベースのフィルタ（`location` / `region` / `zone` ＋ `resourceName` の地域）を実ログに当てて件数を比較（東京＝h、大阪＝d の前提） | RESULTS.md 2.2。グローバルなリソースとプロジェクト共通以外は h / d に分かれた |
| 16:42:35 | シンク・バケット・Data Access 検証設定を apply（`sinks.tf`、`dataaccess.tf`） | Pub/Sub トピックへの権限付与が `Service account service-<番号>@gcp-sa-logging... does not exist` で失敗 |
| 16:44 頃 | `gcloud beta services identity create --service=logging.googleapis.com`、`gcloud logging settings describe` を実行して再 apply | 成功。ドメイン制限下でもサービスエージェントへの Publisher 付与は通った（RESULTS.md 4 章） |
| 16:44:05〜16:49:21 | 検証用イベントを一括発生（`events.sh`: CAS 発行、Scheduler、FW 無効化、VM 停止・起動、guestTerminate、GCS 読み書き、Pub/Sub、CertMgr 参照、SCC 更新） | 全部実施。guestTerminate は batch-01 の起動スクリプトを `shutdown` にして reset（16:48:50 TERMINATED） |
| 16:47 | シンクが全件を振り分け始めた | 作成（16:42）から約 4〜5 分。以降、条件式の一致件数と h バケット・Pub/Sub に届いた件数が完全一致 |
| 16:51 | Pub/Sub の publish / pull を再実施 | Data Access ログは出ない（16:55 時点） |
| 16:52 | `demo-d-job-probe-01` を再実行 | d バケットに実行ログ・監査ログが届いた |
| 16:55 | batch-01 の起動スクリプトを Terraform で元に戻し、`demo-h-job-batch-01-start` で起動 | |
| 16:55 | 全体のまとめを `../logs_summary.md` に作成 | ログ一覧・星取表・包含フィルタ |
| 17:12 | Firewall ログ（INCLUDE_ALL_METADATA）を DENIED・ALLOWED 1 件ずつ取得し、フィールドを確認 | `samples/firewall-*.json`、`../logs_summary.md` 8 章 |
| 17:15 頃 | 要件追加: 共通ログ（IAM・SCC など）は東京のバケットへ。必要なログだけに絞る | v2 フィルタ（必要 AND NOT 大阪 → h、必要 AND 大阪 → d）を作成し、16:20〜16:56 の実ログで評価（`../logs_summary.v2.md`） |
| 17:15 頃 | Pub/Sub の Data Access を再確認 | `GetTopic` / `GetSubscription`（Terraform の refresh、DATA_READ）は記録された。publish / pull は記録されない |
| 17:23:20 | v2 フィルタを h / d のシンクに apply | 17:27 から反映（約 4 分） |
| 17:29〜17:31 | v2 確認用イベント（Scheduler h / d、FW ルールの一時無効化、SCC ミュートルール更新、GCS 読み書き、Certificate Manager 参照） | 条件式と実バケットが完全一致（東京 532 / 大阪 4）。共通ログは東京へ、不要な Data Access はどちらにも入らない |
| 17:36 | VM のゲスト側のログ（`MWLIDExtension`）の行き先を確認 | `_Default` のみ。東京のバケットには入らない |
| 17:40 頃 | `../logs_summary.v2.md` 3 章を東京用・大阪用の包含フィルタ全文で書き直し | デプロイ済みのフィルタと一致することを確認 |
| 18:15:48〜18:15:55 | （承認済み）IAM: `demo-h-scheduler-sa` に `roles/logging.viewer` を付与 → 取り消し。SCC 通知設定の説明を更新 | `SetIamPolicy`（ADD・REMOVE）と `UpdateNotificationConfig` が東京のバケットに入った。大阪には入らない（`../logs_summary.v2.md` 5.1）。Datadog 側はスクリプトの誤りで未確認 |
| 23:20 | 証明書の期限ログ・SCC Findings を確認（監視は 20:33 頃に終了） | `demo-h-cert-02` は 19:20:58 に期限切れになったが、期限ログは出ていない。SCC Findings も 0 件 |
| 23:29〜23:32 | （ユーザー指示）KMS・MIG・Backup and DR・証明書（cert-03 = 5 日、グローバル gcert-01 = 5 日）を追加（`extras.tf`） | ゾーン名の誤りで 1 回失敗して修正。**誤って cert-02 が新しい 3 時間の証明書に更新された**（`-target` に `depends_on = [module.env]` のリソースを含めたため module 全体が対象になった） |
| 23:32 | 手動バックアップ（1 回目） | `bdr_backup_restore_jobs` に FAILED（CMEK ディスク付きの VM は CMEK 非対応のボールトにバックアップできない） |
| 23:43 | CMEK ディスクを batch-01 から web-02 に付け替え、手動バックアップ（2 回目） | SUCCESSFUL。`bdr_backup_plan_jobs` は出ない |
| 23:47〜23:50 | MIG の FW を無効化して自動修復 | `instance_group_manager_events`（TIMEOUT / HEALTHY）、`repair.recreateInstance`（System Event） |
| 23:50:49 | 包含フィルタ・Datadog 条件に `instance_group_manager_events`、`bdr_backup_restore_jobs`、`bdr_backup_plan_association_source_jobs` を追加 | |
| 23:56〜23:59 | 確認用イベント（KMS 参照・暗号化・更新、手動バックアップ、MIG 自動修復） | 東京のバケットに必要なものだけ入った。KMS の Data Access は `_Default` のみ |
| 00:05 頃 | 証明書の期限ログ・`bdr_backup_plan_jobs` の監視を開始（30 分ごと、最大 26 時間） | |
| 12/04 05:41 | 証明書の期限ログ（自動） | `demo-h-cert-02` に `EXPIRED`、`demo-h-cert-03` に `CLOSE_TO_EXPIRY`（東京リージョン）。06:39 に `demo-h-gcert-01`（グローバル）に `CLOSE_TO_EXPIRY`。東京のバケットに入った |
| 12/04 07:13 | SCC Findings（自動） | 48 件。Pub/Sub 通知に届いた。Cloud Logging には出ない |
| 12/04 16:33 | 最終確認（監視結果・SCC・`bdr_backup_plan_jobs`） | `bdr_backup_plan_jobs` は出ていない（定期バックアップ未実行） |
| 12/04 16:35 | （ユーザー指示の最終確認の一部）SCC 検出結果 `OPEN_RDP_PORT` を MUTED → UNMUTED | プロジェクトの監査ログには出ない（組織のログは未確認） |
| 12/04 16:39 | （ユーザー指示）`scc-project` を destroy | 8 リソース削除。`DeleteMuteConfig`（Admin Activity）、`DeleteNotificationConfig`（Data Access）を確認 |
| 12/04 16:39〜16:44 | （ユーザー指示）`log-sources` を destroy | 84 リソース削除。**バックアップボールトだけ失敗**（`Backupvault contains backups, cannot be deleted`。最小強制保持 1 日のため）。12/05 00:15 UTC 以降に自動で destroy を再実行する設定にした |
| 12/04 17:00 頃 | （ユーザー承認）`default` VPC とファイアウォールルール 4 本を削除 | 使っているリソースが無いことを確認してから削除 |
| 12/04 17:00 頃 | （ユーザー指示）公開リポジトリの履歴からステークホルダーの名前を削除（直近コミットを修正して force push） | 書き換え後のコミットに該当する文字列は無い |
| 12/04 17:00 頃 | バックアップのジョブログを再確認 | **定期バックアップ（12/03 23:47）も `bdr_backup_restore_jobs` に `SCHEDULED_BACKUP` として出ていた**。`bdr_backup_plan_jobs` は出ていない |
| 12/05 00:18 | バックアップボールトの destroy を自動で再実行（1 回目） | まだ `Backupvault contains backups` で失敗（バックアップの保持期限 12/04 23:56 を過ぎても、すぐには消えない） |
| 12/05 00:48 | 同（2 回目） | **成功**（ボールトと API の state 3 件）。Terraform の state は空になった |
