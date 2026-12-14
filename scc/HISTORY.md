# scc 作業履歴（2026-12-08、時刻は UTC）

| 時刻 | 作業 | 結果・メモ |
|---|---|---|
| 09:0x | 公式ドキュメントを確認（SCC audit logging、Cloud Audit Logs、Logging access control、log views） | README 1 章 |
| 09:0x | 過去 30 日の SCC の監査ログを確認 | activity と data_access だけ。**system_event は 0 件**。`securitycentermanagement` の `UpdateSecurityCommandCenter`・`GenerateServiceAccounts`（12/03、activity）も出ていた |
| 09:0x | gmail に SA の Token Creator を付けられるか試した（`scc-probe-tmp` を作って付与） | **拒否**（`constraints/iam.allowedPolicyMemberDomains`）。SA はすぐ削除。SA キーも組織ポリシーで作れないため、Cloud Run ジョブ（ランナー SA）経由にした |
| 09:06:29〜09:07:04 | `terraform apply`（20 リソース） | エラー無し。ミュートルール作成（`CreateMuteConfig`） |
| 09:07:09 | ミュートルールを更新（gcloud、`--billing-project` 付き） | `UpdateMuteConfig` が activity に出た（RESULTS 1 章） |
| 09:11:18〜09:12:39 | IAM の反映を 4 分待ってから、ジョブ `scc-lv-check` を実行（MODE=read、実行 `scc-lv-check-qdmbv`） | 5 つの SA × 5 項目。仮説どおり（RESULTS 3 章）。ランナー SA に `logging.logWriter` が無くてもジョブのログは出た |
| 09:13:15〜09:13:42 | ジョブを MODE=denied で実行（実行 `scc-lv-check-4w6hf`） | 5 つの SA ともミュートルールの作成を拒否された。**拒否も activity に ERROR で残った**（RESULTS 4 章） |
| 09:20:41 | （追加の質問「直接ミュートはログが出ない？」）検出結果 `<F>`（DEFAULT_NETWORK）を組織パスで MUTED。Data Access 設定は無し | プロジェクトのログには何も出ない。組織のログは gmail に権限が無く `PERMISSION_DENIED` |
| 09:21:04 | Terraform で `securitycenter` の DATA_WRITE を有効化（`google_project_iam_audit_config`、`-target`） | |
| 09:23:13 | 同じ検出結果を **組織パス**（`organizations/<組織>/sources/...`）で UNMUTED | プロジェクトのログに **出ない** |
| 09:23:15 | **プロジェクトパス**（`projects/<PJ>/sources/...`）で MUTED | `SetMute`（data_access、DATA_WRITE）がプロジェクトに **出た** |
| 09:23:22 | プロジェクトパスで UNMUTED（元の状態に戻した。mute は UNDEFINED → UNMUTED） | `SetMute` が出た（ログの到着は約 15 秒後） |
| 10:33:07〜10:33:3x | （ユーザー指示）`terraform destroy`（21 リソース。DATA_WRITE の監査設定を含む） | 完了。SA・Cloud Run ジョブ・監査設定が消えたことを確認。`DeleteMuteConfig` が activity に出た（resourceName はルール名）。`run`・`iamcredentials`・`securitycenter` API は残した |
