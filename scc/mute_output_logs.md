# SCC の検出結果のミュートを監査ログに出す設定

SCC の「ミュート」の操作を Cloud Logging（プロジェクトの監査ログ）に記録して確認するための設定と手順。
2026-12-08 に実機で確認した（詳細は `RESULTS.md` 1・4・5 章、経緯は `HISTORY.md`）。

- `<PJ>`: プロジェクト ID、`<ORG>`: 組織 ID、`<S>`: ソース ID、`<F>`: 検出結果 ID

---

## 1. まとめ

ミュートには 2 種類あり、記録される監査ログが違う。

| 操作 | API（methodName の末尾） | 権限の種類 | ログ | 記録の設定 | 見るのに必要なロール |
|---|---|---|---|---|---|
| **ミュートルール** の作成・更新・削除 | `CreateMuteConfig`／`UpdateMuteConfig`／`DeleteMuteConfig` | ADMIN_WRITE | **activity**（Admin Activity、`_Required`） | **不要**（常に記録される） | `roles/logging.viewer` |
| **検出結果の直接ミュート**・解除 | `SetMute` | DATA_WRITE | **data_access**（Data Access、`_Default`） | **必要**（`securitycenter` の DATA_WRITE） | **`roles/logging.privateLogViewer`** |
| 複数の検出結果の一括ミュート | `BulkMuteFindings`（LRO） | DATA_WRITE | data_access | 必要 | 同上 |

**直接ミュートをプロジェクトのログに出す条件は 3 つ**:

1. プロジェクトで `securitycenter.googleapis.com` の Data Access 監査ログの **DATA_WRITE** を有効にする
2. 検出結果を **プロジェクトパス**（`projects/<PJ>/sources/<S>/locations/global/findings/<F>`）で指定してミュートする
3. ログを見る人に **`roles/logging.privateLogViewer`** を付ける

どれか 1 つでも欠けると「ログが出ない（見えない）」ように見える。

---

## 2. 設定

### 2.1 Data Access 監査ログ（DATA_WRITE だけ）を有効にする

DATA_READ・ADMIN_READ（一覧・参照）は、コンソールで見るだけで大量に出るので有効にしない。

Terraform:

```hcl
resource "google_project_iam_audit_config" "securitycenter" {
  project = var.project_id
  service = "securitycenter.googleapis.com"

  audit_log_config {
    log_type = "DATA_WRITE"
  }
}
```

gcloud の場合は、プロジェクトの IAM ポリシーの `auditConfigs` に次を追加して `gcloud projects set-iam-policy` する（ポリシー全体を書き換えるので、取得 → 編集 → 反映の順で行う）。

```yaml
auditConfigs:
- service: securitycenter.googleapis.com
  auditLogConfigs:
  - logType: DATA_WRITE
```

- 反映は数十秒〜数分。今回は有効化の 2 分後の操作で記録された。
- 監査設定はプロジェクトに付けた。組織で付けると配下の全プロジェクトに効くが、今回は未確認。

### 2.2 ログを見る人の権限

| ロール | activity（ミュートルール） | data_access（直接ミュート） |
|---|---|---|
| `roles/securitycenter.adminViewer`（SCC の閲覧だけ） | ×（PERMISSION_DENIED） | × |
| `roles/logging.viewer` | ○ | **エラーにならず 0 件**（data_access は見えない） |
| `roles/logging.privateLogViewer` | ○ | **○** |

- SCC の権限はログを見るのに関係しない。Logging のロールが必要。
- `logging.viewer` で 0 件になったときは、`--bucket=_Default --location=global --view=_AllLogs` を付けて読み直す。権限が無ければ PERMISSION_DENIED になるので、「ログが無い」のか「見えない」のかを区別できる。

### 2.3 ミュートする人の権限・注意

- 必要な権限: `securitycenter.findings.setMute`（例: `roles/securitycenter.findingsMuteSetter`、`roles/securitycenter.findingsEditor`）
- ユーザーの認証情報で SCC API を呼ぶときは quota project が必須（gcloud は `--billing-project=<PJ>`、Terraform は provider に `user_project_override = true` と `billing_project`）。無いと 403。

---

## 3. ミュートのしかた（ログに出る指定）

`gcloud scc findings list` が返す検出結果の名前は **組織パス**（`organizations/<ORG>/sources/<S>/locations/global/findings/<F>`）。**そのまま使うとプロジェクトのログには出ない**。先頭を `projects/<PJ>` に置き換えてから操作する。

```sh
PJ=<PJ>

# 検出結果を探す（名前は organizations/... で返る）
gcloud scc findings list projects/$PJ --location=global --billing-project=$PJ \
  --filter='category="DEFAULT_NETWORK"' --format='value(finding.name,finding.mute)'

# ソース ID と検出結果 ID を取り出して、プロジェクトパスで指定する
NAME=organizations/<ORG>/sources/<S>/locations/global/findings/<F>   # 上の結果
F=projects/$PJ/${NAME#organizations/*/}                               # → projects/<PJ>/sources/<S>/locations/global/findings/<F>

# ミュート（ログに出る）
gcloud scc findings set-mute "$F" --mute=MUTED --billing-project=$PJ

# 解除（これもログに出る）
gcloud scc findings set-mute "$F" --mute=UNMUTED --billing-project=$PJ
```

実機の結果（同じ検出結果、DATA_WRITE 有効）:

| 指定のしかた | プロジェクトのログ |
|---|---|
| `organizations/<ORG>/sources/...` | **出ない**（組織のログに書かれる見込み。組織の権限が無く未確認） |
| `projects/<PJ>/sources/...` | **出る** |

- 解除すると mute の状態は `UNMUTED`（手動で解除した扱い）になり、元の `UNDEFINED` には戻らない。`UNMUTED` の検出結果は、静的なミュートルールで再びミュートされない。

---

## 4. 確認のしかた

```sh
gcloud logging read '
  logName="projects/<PJ>/logs/cloudaudit.googleapis.com%2Fdata_access"
  AND protoPayload.serviceName="securitycenter.googleapis.com"
  AND protoPayload.methodName:"SetMute"' \
  --project=<PJ> --freshness=1h \
  --format='value(timestamp,protoPayload.authenticationInfo.principalEmail,protoPayload.request.mute,protoPayload.resourceName)'
```

出たログの主な項目:

| 項目 | 値 |
|---|---|
| logName | `projects/<PJ>/logs/cloudaudit.googleapis.com%2Fdata_access` |
| methodName | `google.cloud.securitycenter.v2.SecurityCenter.SetMute` |
| `authorizationInfo` | `securitycenter.findings.setMute`、`permissionType: DATA_WRITE` |
| `resourceName`・`request.name` | `projects/<PJ>/sources/<S>/locations/global/findings/<F>` |
| `request.mute` | `MUTED`／`UNMUTED` |
| 到着までの時間 | 操作の約 3〜15 秒後 |

ミュートルールの操作（activity）も合わせて拾う場合:

```
protoPayload.serviceName="securitycenter.googleapis.com"
AND protoPayload.methodName:("SetMute" OR "BulkMuteFindings" OR "MuteConfig")
```

---

## 5. まだ確認していないこと

| 項目 | 確かめ方 |
|---|---|
| 組織パスで指定したミュートが組織のログに出るか、組織の Data Access 設定が要るか | 組織の権限があるユーザーで、組織のログ（`gcloud logging read --organization=<ORG>`）を読む |
| コンソールでミュートしたとき、どちらのパスで呼ばれるか（プロジェクトのログに出るか） | コンソールでミュートして、4 章のコマンドで確認する |
| ミュートルールによる自動ミュート（ルールに一致した検出結果がミュートされること）がログに出るか | ルールを作って一致する検出結果を待つ（今回はルールの作成・更新しか見ていない） |
| `BulkMuteFindings` のログの出方 | `gcloud scc findings bulk-mute --project=<PJ>` を実行する |
