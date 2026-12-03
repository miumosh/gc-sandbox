# Data Access 監査ログの検証用（整理資料 K3・B4・B9・7.5）
#   privateca は apis.tf、securitycenter は ../scc-project で設定している
#   google_project_iam_audit_config はサービス単位で権威的（他サービスの設定には影響しない）

variable "enable_data_access_tests" {
  type    = bool
  default = true
}

locals {
  data_access_tests = var.enable_data_access_tests ? {
    # B9: Datadog 転送トピックへの publish / pull が監査ログになるか（ループの確認）
    "pubsub.googleapis.com" = ["DATA_READ", "DATA_WRITE"]
    # 一覧 No.14: GCS のオブジェクトの読み書き
    "storage.googleapis.com" = ["DATA_READ", "DATA_WRITE"]
    # B4: Certificate Manager の参照（Get / List）は ADMIN_READ
    "certificatemanager.googleapis.com" = ["ADMIN_READ"]
  } : {}
}

resource "google_project_iam_audit_config" "tests" {
  for_each = local.data_access_tests

  project = var.project_id
  service = each.key

  dynamic "audit_log_config" {
    for_each = each.value
    content {
      log_type = audit_log_config.value
    }
  }
}

# GCS の Data Access を出すための検証用バケット（東京 = h）
resource "google_storage_bucket" "test" {
  count = var.enable_data_access_tests ? 1 : 0

  name                        = "${var.sys}-h-gcs-test-${data.google_project.this.number}"
  location                    = "asia-northeast1"
  uniform_bucket_level_access = true
  force_destroy               = true

  depends_on = [google_project_service.this]
}

data "google_project" "this" {
  project_id = var.project_id
}
