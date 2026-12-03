# [一覧No.25] Cloud Scheduler 実行ログ → log_id("cloudscheduler.googleapis.com/executions"), resource.type="cloud_scheduler_job"
#   ジョブ名: <p>-job-<VM>-<stop|start>。年 1 回（1/1 0:00）のスケジュールにし、検証では手動実行する

resource "google_service_account" "scheduler" {
  account_id   = "${local.p}-scheduler-sa"
  display_name = "log-sources verify Scheduler SA (${var.env})"
}

# 対象 VM 単位で付与（カスタムロールは削除後しばらく ID を再利用できないため、事前定義ロールを使う）
resource "google_compute_instance_iam_member" "scheduler" {
  for_each = local.vms

  zone          = each.value.zone
  instance_name = google_compute_instance.vm[each.key].name
  role          = "roles/compute.instanceAdmin.v1"
  member        = "serviceAccount:${google_service_account.scheduler.email}"
}

locals {
  scheduler_jobs = merge(
    merge([
      for k, v in local.vms : {
        for action in ["stop", "start"] :
        "${k}-${action}" => { zone = v.zone, target = "${local.p}-${k}", action = action }
      }
    ]...),
    {
      # 失敗（severity=ERROR）を出すため、存在しない VM を起動するジョブ
      "notfound-start" = { zone = var.zones[0], target = "${local.p}-notfound", action = "start" }
    }
  )
}

resource "google_cloud_scheduler_job" "vm" {
  for_each = local.scheduler_jobs

  name             = "${local.p}-job-${each.key}"
  region           = var.region
  schedule         = "0 0 1 1 *"
  time_zone        = var.scheduler_time_zone
  attempt_deadline = "60s"

  retry_config {
    retry_count = 0
  }

  http_target {
    http_method = "POST"
    uri         = "https://compute.googleapis.com/compute/v1/projects/${var.project_id}/zones/${each.value.zone}/instances/${each.value.target}/${each.value.action}"

    oauth_token {
      service_account_email = google_service_account.scheduler.email
      scope                 = "https://www.googleapis.com/auth/cloud-platform"
    }
  }

  depends_on = [google_compute_instance_iam_member.scheduler]
}
