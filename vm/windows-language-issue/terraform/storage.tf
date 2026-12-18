# ISO（Languages and Optional Features）を閉域の VM に持ち込むためのバケット
resource "google_storage_bucket" "lof" {
  name                        = "${var.project_id}-${var.name_prefix}-lof"
  location                    = var.region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true # 組織ポリシーで強制
  public_access_prevention    = "enforced"
  force_destroy               = true # destroy で ISO ごと消す

  soft_delete_policy {
    retention_duration_seconds = 0 # ISO（約 6.4GB）を削除した後の保管料を避ける
  }

  labels = { purpose = "wli-lof-iso" }
}

# VM のサービスアカウント：このバケットの読み取りだけ
resource "google_service_account" "vm" {
  account_id   = "${var.name_prefix}-vm"
  display_name = "wli VM (LOF ISO reader)"
}

resource "google_storage_bucket_iam_member" "vm_reader" {
  bucket = google_storage_bucket.lof.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.vm.email}"
}
