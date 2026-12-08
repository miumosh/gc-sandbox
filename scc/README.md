# scc: SCC の管理操作ログ（Admin Activity）を見るのに何が必要か

SCC の管理操作の監査ログ（`cloudaudit.googleapis.com/activity`）を見るために必要な設定と権限を、権限の違う SA で実際に読んで確かめる。
結果は `RESULTS.md`、経緯は `HISTORY.md`、費用は `COST.md`、まとめは `knowledge.md`。

- 対象: 検証用プロジェクト `<PJ>`（組織 `<ORG>` の下。SCC は組織から Standard を継承）
- 作業者: 個人の Google アカウント（gmail。プロジェクトのオーナー。組織の権限は無い）
- 前回の検証: `../log/log_sink/scc-project`（どの操作が activity と data_access のどちらに出るか）

---

## 1. 前提（公式ドキュメント。2026-12-08 に確認）

| # | 内容 | 出典 |
|---|---|---|
| D1 | SCC の API は、必要な権限の種類が **ADMIN_WRITE なら Admin Activity**、**ADMIN_READ・DATA_READ・DATA_WRITE なら Data Access** に記録される | SCC audit logging |
| D2 | ADMIN_WRITE の例: ミュートルール・BigQuery エクスポート・カスタムモジュール・リソース値設定の作成・更新・削除、`SetIamPolicy`、`Update*Settings`、`UpdateOrganizationSettings` | 同上 |
| D3 | DATA_WRITE の例: 通知設定の作成・削除、検出結果の状態変更（`findings.update`）、ミュート（`bulkMuteUpdate`） | 同上 |
| D4 | SCC を有効にしたレベル（プロジェクト・組織）によって、監査ログに出る操作と出ない操作がある | 同上（Notes） |
| D5 | **Admin Activity は常に記録され、設定・除外・無効化はできない**（Logging API を無効にしても記録される） | Cloud Audit Logs overview |
| D6 | Admin Activity・System Event は、ログが発生したプロジェクトの **`_Required` バケット** に入る。Data Access は **`_Default` バケット** | 同上 |
| D7 | **Logs Viewer（`roles/logging.viewer`）** で `_Required` のログ全部と、`_Default` バケットの `_Default` ビュー（Data Access を除く）が読める | Logging access control |
| D8 | Data Access も読むには **Private Logs Viewer（`roles/logging.privateLogViewer`）** が要る | 同上 |
| D9 | 特定のビューだけ読ませるには、`roles/logging.viewAccessor` をビューに付けるか、プロジェクトに IAM 条件付きで付ける | 同上 |
| D10 | System Event は「ユーザー操作ではなく Google のシステムが設定を変えたとき」のログ。SCC のドキュメントに System Event の記載は無い | Cloud Audit Logs overview |

ドキュメントには、監査ログを見るのに **SCC 側の権限（`securitycenter.*`）が要るという記載は無い**。これを実機で確かめる。

- `roles/securitycenter.adminViewer`（SCC の READ）には `logging.*` の権限が 1 つも無い（`gcloud iam roles describe` で確認）
- `roles/logging.viewer` には `logging.logEntries.list` があり、`logging.privateLogEntries.list` は無い
- `roles/owner` には `iam.serviceAccounts.getAccessToken` が無い

## 2. 仮説

| 権限 | activity（SCC 管理操作） | data_access（SCC） | SCC API の参照 |
|---|---|---|---|
| ロール無し | × | × | × |
| SCC の READ だけ（`securitycenter.adminViewer`） | **×**（ログの権限が無い） | × | ○ |
| `logging.viewer` | **○** | ×（エラーではなく 0 件になる？） | × |
| `logging.privateLogViewer` | ○ | ○ | × |
| `logging.viewAccessor`（`_Required/_AllLogs` だけ） | ○（ビューを指定したとき） | × | × |

→ 「SCC の管理操作ログを見る」のに必要なのは **Logging の閲覧権限**であって、SCC の READ 権限ではない、という仮説。

## 3. 構成（Terraform）

| リソース | 名前 | 目的 |
|---|---|---|
| API | `securitycenter`、`run`、`iamcredentials` | |
| ミュートルール | `scc-lv-mute-01` | ADMIN_WRITE を起こす（作成・更新・削除） |
| SA × 5 | `scc-lv-none`／`-sccview`／`-logview`／`-private`／`-reqview` | 2 章の権限パターン |
| SA | `scc-lv-runner` | 上の 5 つになりすます（各 SA の `serviceAccountTokenCreator`）。プロジェクトのロールは無し |
| Cloud Run ジョブ | `scc-lv-check`（東京） | ランナーとして `check.sh.tftpl` を実行し、各 SA で `gcloud logging read` と `gcloud scc muteconfigs list` を実行する |

**なぜ Cloud Run ジョブを使うか**: 作業者（gmail）は組織のドメイン制限（`iam.allowedPolicyMemberDomains`）のため、SA の Token Creator を付けられない（2026-12-08 に試して拒否された）。SA キーの作成も組織ポリシー（`iam.managed.disableServiceAccountKeyCreation`）で禁止されている。そこで同じ組織の SA（ランナー）を経由して、なりすましで読む。

## 4. テスト手順

1. `terraform apply`。ミュートルールの作成（`CreateMuteConfig`）が activity に出る
2. ミュートルールを更新（`gcloud scc muteconfigs update`、`UpdateMuteConfig`）
3. IAM の反映を数分待ってから、ジョブを実行（`gcloud run jobs execute scc-lv-check --region asia-northeast1 --wait`）。ジョブのログの `RESULT|...` を表にする
4. `MODE=denied` でジョブを実行し、権限の無い SA がミュートルールを作ろうとして拒否されたことが activity に残るかを見る
5. System Event に SCC のログがあるかを過去 30 日で探す
6. 結果をまとめたあと、**承認を得てから** `terraform destroy`（`DeleteMuteConfig` が出る）

## 5. 費用（見込み）

ほぼ $0。

| 項目 | 見込み |
|---|---|
| SA、IAM、ミュートルール | 無料 |
| SCC | Standard（組織から継承）、$0 |
| Cloud Run ジョブ | 1 回 1〜3 分 × 数回。無料枠（月 180,000 vCPU 秒・360,000 GiB 秒）に収まる |
| Cloud Logging | 監査ログ・ジョブのログ数百件（数 MB 未満）。無料枠（月 50 GiB）内 |
| イメージの取得 | `gcr.io` の公開イメージ。料金はかからない |

## 6. 片付け

```sh
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform destroy
```

`run`・`iamcredentials`・`securitycenter` API は残す（`disable_on_destroy = false`。無料）。
