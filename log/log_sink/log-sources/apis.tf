# プロジェクト共通（h / d で共有）の設定

locals {
  services = [
    "compute.googleapis.com",
    "logging.googleapis.com",
    "cloudscheduler.googleapis.com",
    "certificatemanager.googleapis.com",
    "privateca.googleapis.com",
    "pubsub.googleapis.com",
    "storage.googleapis.com",
  ]
}

resource "google_project_service" "this" {
  for_each = toset(local.services)

  service            = each.value
  disable_on_destroy = false
}

# Data Access 監査ログ: privateca の DATA_WRITE のみ有効化（CA の証明書発行 CreateCertificate を記録する）
#   このプロジェクトには既存の auditConfigs が無いことを確認済み（2026-12-03）。
#   google_project_iam_audit_config はサービス単位で権威的なので、privateca 以外の設定には影響しない。
#   Pub/Sub の Data Access は有効化しない（Datadog 転送のループ防止。整理資料 B9）
resource "google_project_iam_audit_config" "privateca" {
  count = anytrue([for e in values(var.envs) : e.enable_cas]) ? 1 : 0

  project = var.project_id
  service = "privateca.googleapis.com"

  audit_log_config {
    log_type = "DATA_WRITE"
  }
}
