output "job" {
  value = google_cloud_run_v2_job.check.name
}

output "viewers" {
  value = { for k, sa in google_service_account.viewer : k => sa.email }
}
