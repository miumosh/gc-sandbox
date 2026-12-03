output "topic" {
  value = google_pubsub_topic.scc_findings.id
}

output "subscription" {
  value = google_pubsub_subscription.scc_findings.id
}

output "notification_config" {
  value = google_scc_v2_project_notification_config.findings
}
