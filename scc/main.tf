# SCC の管理操作（Admin Activity 監査ログ）を「誰が・どの権限で」見られるかを実機で確かめる
#
#   1. SCC の管理操作を発生させる : ミュートルールの作成・更新・削除（ADMIN_WRITE → cloudaudit.googleapis.com/activity）
#   2. 権限の違う SA を用意する    : 下の local.viewers（ロール無し / SCC 閲覧 / Logs Viewer / Private Logs Viewer / _Required ビューだけ）
#   3. 各 SA としてログを読む      : Cloud Run ジョブ（ランナー SA）から --impersonate-service-account で読む
#
# 自分（gmail のプロジェクトオーナー）に SA のトークン作成権限を付けられない（組織のドメイン制限）ため、
# 同じ組織の SA（ランナー）を経由してなりすます。ランナー SA 自体にはプロジェクトのロールを付けない。

locals {
  prefix = "scc-lv"

  required_all_logs_view = "projects/${var.project_id}/locations/global/buckets/_Required/views/_AllLogs"

  # ラベル => プロジェクトに付けるロール（null はロール無し）
  viewers = {
    none    = null                                # 何も無い
    sccview = "roles/securitycenter.adminViewer"  # SCC の READ だけ（ログの権限なし）
    logview = "roles/logging.viewer"              # Logs Viewer
    private = "roles/logging.privateLogViewer"    # Private Logs Viewer（Data Access も読める）
    reqview = "roles/logging.viewAccessor"        # _Required バケットの _AllLogs ビューだけ（IAM 条件で限定）
  }
}

resource "google_project_service" "this" {
  for_each = toset([
    "securitycenter.googleapis.com",
    "run.googleapis.com",
    "iamcredentials.googleapis.com",
  ])

  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# 1. SCC の管理操作（Admin Activity を出すため）
# ---------------------------------------------------------------------------
resource "google_scc_v2_project_mute_config" "test" {
  mute_config_id = "${local.prefix}-mute-01"
  project        = var.project_id
  location       = "global"
  description    = "audit log viewer test"
  filter         = "category=\"OPEN_TELNET_PORT\""
  type           = "STATIC"

  depends_on = [google_project_service.this]
}

# ---------------------------------------------------------------------------
# 2. 権限の違う SA
# ---------------------------------------------------------------------------
resource "google_service_account" "viewer" {
  for_each = local.viewers

  account_id   = "${local.prefix}-${each.key}"
  display_name = "SCC audit log viewer test: ${each.key}"
}

resource "google_project_iam_member" "viewer" {
  for_each = { for k, v in local.viewers : k => v if v != null && k != "reqview" }

  project = var.project_id
  role    = each.value
  member  = google_service_account.viewer[each.key].member
}

# _Required バケットの _AllLogs ビューだけを読める（プロジェクトに付けて IAM 条件でビューを限定）
resource "google_project_iam_member" "reqview" {
  project = var.project_id
  role    = local.viewers.reqview
  member  = google_service_account.viewer["reqview"].member

  condition {
    title      = "required-alllogs-only"
    expression = "resource.name == \"${local.required_all_logs_view}\""
  }
}

# ---------------------------------------------------------------------------
# 3. 確認用ランナー（Cloud Run ジョブ）
# ---------------------------------------------------------------------------
resource "google_service_account" "runner" {
  account_id   = "${local.prefix}-runner"
  display_name = "SCC audit log viewer test: runner (impersonates viewers)"
}

# ランナー → 各 SA のなりすまし。プロジェクトのロールは付けない
resource "google_service_account_iam_member" "runner_token" {
  for_each = local.viewers

  service_account_id = google_service_account.viewer[each.key].name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = google_service_account.runner.member
}

resource "google_cloud_run_v2_job" "check" {
  name                = "${local.prefix}-check"
  location            = var.region
  deletion_protection = false

  template {
    task_count = 1
    template {
      service_account = google_service_account.runner.email
      max_retries     = 0
      timeout         = "900s"

      containers {
        image   = "gcr.io/google.com/cloudsdktool/google-cloud-cli:slim"
        command = ["bash", "-c"]
        args = [templatefile("${path.module}/check.sh.tftpl", {
          project   = var.project_id
          freshness = var.freshness
          viewers   = join(" ", [for k in keys(local.viewers) : "${k}=${google_service_account.viewer[k].email}"])
        })]

        resources {
          limits = {
            cpu    = "1"
            memory = "1Gi"
          }
        }
      }
    }
  }

  depends_on = [
    google_project_service.this,
    google_service_account_iam_member.runner_token,
  ]
}

# ---------------------------------------------------------------------------
# 4. 追加（09:2x）: 検出結果の直接ミュート（SetMute、DATA_WRITE）がログに出るかを見るため、
#    プロジェクトで SCC の Data Access（DATA_WRITE だけ）を有効にする
# ---------------------------------------------------------------------------
resource "google_project_iam_audit_config" "securitycenter" {
  project = var.project_id
  service = "securitycenter.googleapis.com"

  audit_log_config {
    log_type = "DATA_WRITE"
  }
}
