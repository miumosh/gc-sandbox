# SCC の管理操作ログ（Admin Activity）を見るための条件（2026-12-08 の実機確認のまとめ）

詳細は `RESULTS.md`、前提のドキュメントは `README.md` 1 章。

## 1. 結論

| 問い | 答え |
|---|---|
| SCC の管理操作はどのログに出るか | 必要な権限が **ADMIN_WRITE** の操作（ミュートルール・BigQuery エクスポート・カスタムモジュールの作成・更新・削除、`SetIamPolicy`、`Update*Settings` など）は **`cloudaudit.googleapis.com/activity`**。`system_event` には過去 30 日で 1 件も出ていない |
| ログを出すための設定は要るか | **要らない**。Admin Activity は常に記録され、止められない。監査設定（auditConfigs）が無い状態で出た |
| ログを見るのに SCC の READ 権限は要るか | **要らない。SCC の READ（`securitycenter.adminViewer`）だけでは見られない** |
| ログを見るのに何が要るか | Logging の閲覧権限。`roles/logging.viewer`（プロジェクト）か、最小なら `roles/logging.viewAccessor` を `_Required/_AllLogs` ビューに限定して付ける |
| 権限不足で失敗した操作も残るか | **残る**（severity ERROR、`status.code=7`、`granted: false`） |
| 検出結果を直接ミュートしたら | **activity には出ない**（DATA_WRITE）。`securitycenter` の DATA_WRITE を有効にすれば data_access に出る。ただし **検出結果を組織パスで指定するとプロジェクトのログには出ない**（組織のログに出る見込み。未確認）。見るには `logging.privateLogViewer` |

## 2. 操作の種類と必要な設定・権限

| 操作 | 例 | ログ | 記録の設定 | 見るのに必要な権限 |
|---|---|---|---|---|
| ADMIN_WRITE | ミュートルールの作成・更新・削除 | activity（`_Required`） | 不要 | `logging.viewer` など |
| DATA_WRITE | 通知設定の作成・更新・削除、検出結果のミュート・状態変更 | data_access（`_Default`） | `securitycenter.googleapis.com` の DATA_WRITE を有効化 | **`logging.privateLogViewer`** |
| ADMIN_READ・DATA_READ | 設定・ミュートルール・検出結果の参照 | data_access | 有効化（量が多いので通常は無効） | `logging.privateLogViewer` |

## 3. テストでやること・気をつけること

1. **操作する人の権限**: ADMIN_WRITE の操作を起こすには、その操作の SCC 権限（例: ミュートルールなら `roles/securitycenter.muteConfigsEditor`）が要る。権限が無くても「拒否されたログ」は activity に出るので、ログの確認だけならそれでもよい。
2. **quota project**: ユーザーの認証情報で SCC API を呼ぶときは quota project が必須（gcloud なら `--billing-project=<PJ>`、Terraform なら `user_project_override = true` と `billing_project`）。SA の認証情報なら不要だった。
3. **見る人の権限**: Logging の権限を付ける（SCC の権限ではない）。付与後に数分待つ（今回は 4 分で反映済み）。
4. **0 件の罠**: `logging.viewer` で data_access を検索すると、エラーではなく **0 件** になる。「ログが無い」のか「権限が無い」のかを、`--bucket=_Default --location=global --view=_AllLogs` を指定して読んで区別する（権限が無ければ PERMISSION_DENIED になる）。
5. **フィルタ**: `logName="projects/<PJ>/logs/cloudaudit.googleapis.com%2Factivity" AND protoPayload.serviceName="securitycenter.googleapis.com"`。プロジェクトの設定（サービスの有効化など）は `securitycentermanagement.googleapis.com` に出るので、両方を対象にする。
6. **名前で絞るとき**: 作成は `resourceName` が親（`projects/<PJ>/locations/global`）、更新・削除はルール名（`.../muteConfigs/<名前>`）。作成の名前は `protoPayload.request.muteConfigId` を見る。
7. **直接ミュート（`SetMute`）・状態変更（`SetFindingState`）を確かめるとき**: プロジェクトで DATA_WRITE を有効にし、検出結果を `projects/<PJ>/sources/<S>/locations/global/findings/<F>` で指定する。`findings list` が返す `organizations/...` の名前のまま操作すると、プロジェクトのログには出ない（RESULTS 5 章）。
8. **ログが書かれる場所**: プロジェクトレベルの操作はプロジェクトの `_Required`。組織レベルの操作（組織の設定・組織のミュートルール、検出結果のミュートなど）は組織に書かれる見込みで、**組織の `logging.viewer` が要る**（組織の権限が無く未確認）。

## 4. 未確認

| 項目 | 方法 |
|---|---|
| 組織レベルの SCC 操作のログの書き先と、見るのに必要な権限 | 組織のドメインユーザー（組織の権限あり）で、組織のミュートルールを作って組織のログを読む |
| 組織パスで指定した `SetMute` が組織のログに出るか、組織の Data Access 設定が要るか | 同上（プロジェクトのログには出ないことは確認済み） |
| コンソールでミュートしたときにどちらのパスで呼ばれるか | コンソールでミュートして、プロジェクトの data_access に出るかを見る |
| コンソール（ログエクスプローラ）での見え方 | `logging.viewer` だけのユーザーでコンソールを開く（今回は SA で gcloud のみ） |
