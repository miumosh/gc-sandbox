# scc 結果（2026-12-08、時刻は UTC）

## 1. SCC の管理操作で出たログ（オーナーで確認）

| 時刻 | logName | methodName | permission（permissionType） | resourceName | severity |
|---|---|---|---|---|---|
| 09:06:56 | `projects/<PJ>/logs/cloudaudit.googleapis.com%2Factivity` | `google.cloud.securitycenter.v2.SecurityCenter.CreateMuteConfig` | `securitycenter.muteconfigs.create`（ADMIN_WRITE） | `projects/<PJ>/locations/global`（親） | NOTICE |
| 09:07:12 | 同上 | `...v2.SecurityCenter.UpdateMuteConfig` | `securitycenter.muteconfigs.update`（ADMIN_WRITE） | **`projects/<PJ>/locations/global/muteConfigs/scc-lv-mute-01`**（ルール名が入る） | NOTICE |

- どちらも `resource.type="audited_resource"`。**Data Access の監査設定（auditConfigs）は無い状態で出た** → Admin Activity は設定不要（D5 のとおり）。
- 作成は親（`locations/global`）、更新はルールそのものが resourceName になる。前回（`log/log_sink/scc-project` 3 章）は作成だけ見て「名前は入らない」としていたが、**更新・削除では名前が入る**。
- ユーザーの認証情報で `gcloud scc muteconfigs update` を呼ぶときは `--billing-project=<PJ>`（quota project）を付けた（前回の 403 の回避）。

## 2. 過去 30 日の SCC のログ（system_event の有無）

`protoPayload.serviceName=("securitycenter.googleapis.com" OR "securitycentermanagement.googleapis.com")`、過去 30 日をオーナーで検索した。

- 出ていたのは **`activity` と `data_access` だけ。`system_event` は 0 件**。
- `activity` には、`securitycenter` のミュートルール操作のほかに、`securitycentermanagement` の `UpdateSecurityCommandCenter`・`GenerateServiceAccounts`（12/03、SCC を使い始めたとき）も出ていた。

## 3. 権限ごとに読めたか（ジョブ `scc-lv-check-qdmbv`、09:11:52〜09:12:36）

各 SA になりすまして、過去 10 日の SCC の監査ログを読んだ（activity は 6 件、data_access は 12/03〜04 の通知設定の操作 4 件ある状態）。

| SA（付けたロール） | ① activity（プロジェクト指定） | ② data_access（プロジェクト指定） | ③ activity（`_Required/_AllLogs` 指定） | ④ data_access（`_Default/_AllLogs` 指定） | ⑤ SCC API（`muteconfigs list`） |
|---|---|---|---|---|---|
| `none`（無し） | × PERMISSION_DENIED | × | × `logging.views.access` が無い | × | × |
| `sccview`（`securitycenter.adminViewer`） | **×** PERMISSION_DENIED | × | **×** | × | **○** 1 件 |
| `logview`（`logging.viewer`） | **○ 6 件** | **○ だが 0 件**（エラーにならない） | ○ 6 件 | × PERMISSION_DENIED | × |
| `private`（`logging.privateLogViewer`） | ○ 6 件 | ○ **4 件** | ○ 6 件 | ○ 4 件 | × |
| `reqview`（`logging.viewAccessor`、条件で `_Required/_AllLogs` だけ） | **○ 6 件** | ○ だが 0 件 | ○ 6 件 | × | × |

①②はコマンドで `--bucket` を指定しない読み方（`gcloud logging read --project`、コンソールのログエクスプローラの既定の範囲と同じ）。エラーは `Permission denied for all log views`。

わかったこと:

1. **SCC の管理操作ログ（activity）を読むのに、SCC の権限は要らない**。SCC の READ（`securitycenter.adminViewer`）だけでは **読めない**。必要なのは Logging の権限（`logging.viewer` か、`_Required` ビューへの `logging.viewAccessor`）。
2. 逆に、ログを読める SA は SCC API（`muteconfigs list`）を呼べない。ログを見る権限と SCC を見る権限は独立している。
3. `logging.viewer` で data_access を読むと、**エラーにならず 0 件** になる（`_Default` バケットの `_Default` ビューは data_access を除外しているため）。ビューを明示（`_Default/_AllLogs`）すると PERMISSION_DENIED になる。**「0 件 = ログが無い」と誤解しやすい**ので、テストでは権限の不足を疑うこと。
4. 最小の権限は「`roles/logging.viewAccessor` を IAM 条件で `projects/<PJ>/locations/global/buckets/_Required/views/_AllLogs` だけに付ける」。これでもプロジェクト指定の読み方（①）で読めた（読めるビューだけが対象になる）。ただし `_Required` には SCC 以外のサービスの Admin Activity・System Event も全部入っているので、SCC だけに絞ることはできない。
5. IAM の付与から 4 分後の実行で、条件付きの付与も含めて反映されていた。
6. ランナー SA に `roles/logging.logWriter` が無くても、Cloud Run ジョブの標準出力はログに出た。

## 4. 権限の無い操作も activity に残るか（ジョブ `scc-lv-check-4w6hf`、09:13:33〜09:13:39）

5 つの SA でミュートルールの作成（`gcloud scc muteconfigs create`）を試した。全部 PERMISSION_DENIED。

| 項目 | 値 |
|---|---|
| logName | `projects/<PJ>/logs/cloudaudit.googleapis.com%2Factivity`（5 件とも） |
| methodName | `google.cloud.securitycenter.v2.SecurityCenter.CreateMuteConfig` |
| severity | **ERROR** |
| `protoPayload.status` | `code: 7`（PERMISSION_DENIED）、`reason: IAM_PERMISSION_DENIED` |
| `authorizationInfo` | `securitycenter.muteconfigs.create`、`granted: false`、`permissionType: ADMIN_WRITE` |
| `authenticationInfo.principalEmail` | なりすました先の SA（例: `scc-lv-sccview@...`） |
| `serviceAccountDelegationInfo` | ランナー SA、Cloud Run のサービスエージェント（`serverless-robot-prod`）。**なりすましの経路が残る** |

→ **ADMIN_WRITE の操作は、権限不足で失敗しても activity に ERROR として残る**。不正な変更の「試み」も監視できる（例: `protoPayload.status.code=7`）。

なお、`sccview` が 09:12 に呼んだ `ListMuteConfigs`（ADMIN_READ）は、どこにも記録されていない（SCC の Data Access 監査ログを有効にしていないため。D1）。

## 5. 検出結果の直接ミュート（`SetMute`）はログに出るか（09:20〜09:23）

「ミュートルールではなく、検出結果を直接ミュートするとログが出ない」という話の確認。対象は検出結果 `<F>`（`DEFAULT_NETWORK`）。gcloud（`gcloud scc findings set-mute`、`--billing-project` 付き）で実施した。

| 時刻 | Data Access（DATA_WRITE）の設定 | 検出結果の指定のしかた | 操作 | プロジェクトのログ |
|---|---|---|---|---|
| 09:20:41 | 無し | 組織パス `organizations/<組織>/sources/<S>/locations/global/findings/<F>`（`findings list` が返す名前） | MUTED | **出ない** |
| 09:23:13 | **有効**（プロジェクト） | 組織パス | UNMUTED | **出ない** |
| 09:23:15 | 有効 | プロジェクトパス `projects/<PJ>/sources/<S>/locations/global/findings/<F>` | MUTED | **出た**（`data_access`） |
| 09:23:22 | 有効 | プロジェクトパス | UNMUTED | **出た** |

出たログ:

- logName: `projects/<PJ>/logs/cloudaudit.googleapis.com%2Fdata_access`（**activity ではない**）
- methodName: `google.cloud.securitycenter.v2.SecurityCenter.SetMute`
- `authorizationInfo`: `securitycenter.findings.setMute`、`permissionType: DATA_WRITE`
- `resourceName`・`request.name`: プロジェクトパスの検出結果名。`request.mute` に `MUTED`／`UNMUTED`

わかったこと:

1. **直接ミュートは DATA_WRITE なので activity には出ない**。Data Access 監査ログ（`securitycenter.googleapis.com` の DATA_WRITE）を有効にしないと記録されない。→ 噂の「ログが出ない」は、多くの場合これが理由。
2. **有効にしても、検出結果を組織パスで指定するとプロジェクトのログには出ない**。組織のリソースとして扱われ、組織のログに書かれている見込み（gmail は組織のログを読めず `PERMISSION_DENIED`。**未確認**）。組織のログに出すには、組織の Data Access 設定も要るはず（未確認）。
3. 同じ検出結果でも、プロジェクトパスで指定すればプロジェクトの data_access に出る。`gcloud scc findings list projects/<PJ>` は組織パスの名前を返すので、それをそのまま使うと 2 になる。前回（`log/log_sink/scc-project`、12/04）に「DATA_WRITE を有効にしていたのにプロジェクトに出なかった」のも、組織パスで指定したためと考えられる。
4. 見るには **`logging.privateLogViewer`** が要る（data_access なので。3 章の結果から、`logging.viewer` では 0 件になる）。
5. コンソールでミュートしたときに、どちらのパスで API が呼ばれるか（どちらのログに出るか）は **未確認**。
6. 元の状態は mute = UNDEFINED だったが、戻した結果は UNMUTED（手動で解除した扱い。静的ミュートルールで再びミュートされなくなる）。検証環境なので影響は無い。
