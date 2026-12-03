# d（災対）の識別子を持つリソースを 1 つだけ作り、名前・地域で h と振り分けられるかを確かめる
#   d の環境（VM・LB など）は作らないので、ジョブは読み取りだけ（大阪のゾーンの VM 一覧を GET）にして成功ログを出す。
#   出るログ: cloudscheduler.googleapis.com/executions（resource.labels.job_id="demo-d-job-probe-01"、location="asia-northeast2"）

variable "dr_probe" {
  description = "d の識別子で作る Scheduler ジョブ。null で作らない"
  type = object({
    region = string
    zone   = string
  })
  default = {
    region = "asia-northeast2"
    zone   = "asia-northeast2-a"
  }
}

locals {
  dr_p = "${var.sys}-d"
}

resource "google_service_account" "dr_probe" {
  count = var.dr_probe == null ? 0 : 1

  account_id   = "${local.dr_p}-scheduler-sa"
  display_name = "log-sources verify Scheduler SA (d probe)"

  depends_on = [google_project_service.this]
}

# VM 一覧の参照だけ（compute.instances.list）
resource "google_project_iam_member" "dr_probe" {
  count = var.dr_probe == null ? 0 : 1

  project = var.project_id
  role    = "roles/compute.viewer"
  member  = "serviceAccount:${google_service_account.dr_probe[0].email}"
}

resource "google_cloud_scheduler_job" "dr_probe" {
  count = var.dr_probe == null ? 0 : 1

  name             = "${local.dr_p}-job-probe-01"
  description      = "d 識別子の振り分け確認用（読み取りのみ）"
  region           = var.dr_probe.region
  schedule         = "0 0 1 1 *" # 検証では手動実行する
  time_zone        = var.scheduler_time_zone
  attempt_deadline = "60s"

  retry_config {
    retry_count = 0
  }

  http_target {
    http_method = "GET"
    uri         = "https://compute.googleapis.com/compute/v1/projects/${var.project_id}/zones/${var.dr_probe.zone}/instances"

    oauth_token {
      service_account_email = google_service_account.dr_probe[0].email
      scope                 = "https://www.googleapis.com/auth/cloud-platform"
    }
  }

  depends_on = [google_project_iam_member.dr_probe]
}
