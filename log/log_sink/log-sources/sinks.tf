# 包含フィルタの検証用: 実際にログバケット・シンクを作り、ログが振り分けられるかを確かめる
#   前提: 東京（asia-northeast1）= h、大阪（asia-northeast2）= d。同じプロジェクトに同居
#   - 環境別バケット: 必要なログだけ（needed_filter）を地域で振り分ける。共通ログは東京（h）に寄せる（../logs_summary.v2.md）
#   - Datadog 転送: 環境では分けず、ログの種類で絞る（整理資料 7.4 を修正したもの）

variable "enable_sinks" {
  type    = bool
  default = true
}

variable "enable_default_exclusion" {
  description = "_Default シンクに環境別バケットと同じ条件の除外を入れる（整理資料 7.3）"
  type        = bool
  default     = false
}

variable "common_env" {
  description = "東京・大阪に分けられない共通のログを入れる環境（東京 = h）"
  type        = string
  default     = "h"
}

variable "env_bucket_data_access_services" {
  description = "環境別バケットに入れる Data Access のサービス（それ以外の Data Access は _Default に残る）"
  type        = list(string)
  default     = ["privateca.googleapis.com", "securitycenter.googleapis.com", "oracledatabase.googleapis.com"]
}

variable "env_buckets" {
  type = map(string) # env => region
  default = {
    h = "asia-northeast1"
    d = "asia-northeast2"
  }
}

locals {
  # 地域の条件。ラベル名がリソースタイプで違う（location / region / zone）ので全部見る
  #   resourceName の "/locations/<r>" は末尾の / を付けない（Scheduler の CreateJob が .../locations/<r> で終わるため）
  region_filter = {
    for env, r in var.env_buckets : env => join(" OR ", [
      "resource.labels.location=~\"^${r}\"",
      "resource.labels.region=\"${r}\"",
      "resource.labels.zone=~\"^${r}-\"",
      "protoPayload.resourceName:\"/locations/${r}\"",
      "protoPayload.resourceName:\"/regions/${r}/\"",
      "protoPayload.resourceName:\"/zones/${r}-\"",
    ])
  }

  # 必要なログ（整理資料のログ一覧に載っている種類だけ）。これ以外（VM のゲスト側のログなど）は _Default に残る
  needed_filter = join(" OR ", [
    "log_id(\"cloudaudit.googleapis.com/activity\")",
    "log_id(\"cloudaudit.googleapis.com/system_event\")",
    "log_id(\"cloudaudit.googleapis.com/policy\")",
    "(log_id(\"cloudaudit.googleapis.com/data_access\") AND protoPayload.serviceName=(${join(" OR ", [for s in var.env_bucket_data_access_services : "\"${s}\""])}))",
    "log_id(\"compute.googleapis.com/vpc_flows\")",
    "log_id(\"compute.googleapis.com/firewall\")",
    "log_id(\"loadbalancing.googleapis.com/requests\")",
    "log_id(\"compute.googleapis.com/healthchecks\")",
    "log_id(\"cloudscheduler.googleapis.com/executions\")",
    "log_id(\"certificatemanager.googleapis.com/certificates_expiry\")",
    "log_id(\"compute.googleapis.com/instance_group_manager_events\")",            # MIG のヘルス状態の変化（実ログで確認）
    "log_id(\"backupdr.googleapis.com/bdr_backup_restore_jobs\")",                 # バックアップ・リストアのジョブ（実ログで確認）
    "log_id(\"backupdr.googleapis.com/bdr_backup_plan_association_source_jobs\")", # 保護対象の関連付けのジョブ（実ログで確認）
    "log_id(\"backupdr.googleapis.com/bdr_backup_plan_jobs\")",                    # 【想定値】資料の記載。今回の検証では出ていない
    "resource.type=\"oracledatabase.googleapis.com/AutonomousDatabase\"",          # 【想定値】ADB のリソースログ（未契約のため未検証）
  ])

  # 共通（東京・大阪に分けられないもの: IAM・SCC・VPC・FW ルール・シンクなど）は common_env（東京 = h）に寄せる
  #   common_env = 必要 AND NOT（他の環境の地域）、それ以外の環境 = 必要 AND（その環境の地域）
  env_filter = {
    for env, r in var.env_buckets : env => (
      env == var.common_env
      ? "(${local.needed_filter}) AND NOT (${join(" OR ", [for e, f in local.region_filter : "(${f})" if e != env])})"
      : "(${local.needed_filter}) AND (${local.region_filter[env]})"
    )
  }

  # Datadog 転送（アラート元と監査証跡）
  datadog_filter = <<-EOT
    log_id("cloudaudit.googleapis.com/activity")
    OR log_id("cloudaudit.googleapis.com/system_event")
    OR log_id("cloudaudit.googleapis.com/policy")
    OR (
      log_id("cloudaudit.googleapis.com/data_access")
      AND protoPayload.serviceName=("privateca.googleapis.com" OR "oracledatabase.googleapis.com" OR "securitycenter.googleapis.com")
    )
    OR (resource.type="internal_http_lb_rule" AND httpRequest.status>=400)
    OR (
      log_id("compute.googleapis.com/healthchecks")
      AND (
        (jsonPayload.healthCheckProbeResult.healthState="UNHEALTHY" AND jsonPayload.healthCheckProbeResult.previousHealthState="HEALTHY")
        OR (jsonPayload.healthCheckProbeResult.healthState="HEALTHY" AND jsonPayload.healthCheckProbeResult.previousHealthState="UNHEALTHY")
      )
    )
    OR log_id("cloudscheduler.googleapis.com/executions")
    OR log_id("certificatemanager.googleapis.com/certificates_expiry")
    OR log_id("compute.googleapis.com/instance_group_manager_events")
    OR log_id("backupdr.googleapis.com/bdr_backup_restore_jobs")
    OR log_id("backupdr.googleapis.com/bdr_backup_plan_association_source_jobs")
    OR log_id("backupdr.googleapis.com/bdr_backup_plan_jobs")
    OR resource.type="oracledatabase.googleapis.com/AutonomousDatabase"
    OR (log_id("compute.googleapis.com/firewall") AND jsonPayload.disposition="DENIED")
  EOT
}

# 環境別ログバケット（保持 1 日。削除後 7 日は同じ名前を使えないので連番を付ける）
resource "google_logging_project_bucket_config" "env" {
  for_each = var.enable_sinks ? var.env_buckets : {}

  project        = var.project_id
  location       = each.value
  bucket_id      = "${var.sys}-${each.key}-log-bucket-01"
  retention_days = 1
  description    = "env ${each.key} logs (logsink-verify)"

  depends_on = [google_project_service.this]
}

resource "google_logging_project_sink" "env" {
  for_each = var.enable_sinks ? var.env_buckets : {}

  name        = "${var.sys}-${each.key}-log-bucket-sink"
  description = "env ${each.key} (${each.value}) needed logs${each.key == var.common_env ? " + common" : ""} (logsink-verify)"
  destination = "logging.googleapis.com/projects/${var.project_id}/locations/${each.value}/buckets/${google_logging_project_bucket_config.env[each.key].bucket_id}"
  filter      = local.env_filter[each.key]

  # 同じプロジェクトのバケットなので書き込み ID は不要
  unique_writer_identity = true
}

# Datadog 転送先（プロジェクト共通。環境では分けない）
resource "google_pubsub_topic" "datadog" {
  count = var.enable_sinks ? 1 : 0

  name = "${var.sys}-datadog-logs"

  depends_on = [google_project_service.this]
}

# Datadog の代わりに、届いたログを数えるためのサブスクリプション
resource "google_pubsub_subscription" "datadog" {
  count = var.enable_sinks ? 1 : 0

  name                       = "${var.sys}-datadog-logs-sub"
  topic                      = google_pubsub_topic.datadog[0].id
  message_retention_duration = "86400s"
  ack_deadline_seconds       = 60
  expiration_policy {
    ttl = ""
  }
}

resource "google_logging_project_sink" "datadog" {
  count = var.enable_sinks ? 1 : 0

  name                   = "${var.sys}-datadog-logs-sink"
  description            = "logs to Datadog via Pub/Sub (logsink-verify)"
  destination            = "pubsub.googleapis.com/${google_pubsub_topic.datadog[0].id}"
  filter                 = local.datadog_filter
  unique_writer_identity = true
}

# シンクの書き込み ID（Google 管理の SA）に Publisher を付ける
#   【確認ポイント】組織のドメイン制限（iam.allowedPolicyMemberDomains）で拒否されないか
resource "google_pubsub_topic_iam_member" "datadog_sink" {
  count = var.enable_sinks ? 1 : 0

  topic  = google_pubsub_topic.datadog[0].id
  role   = "roles/pubsub.publisher"
  member = google_logging_project_sink.datadog[0].writer_identity
}

# _Default シンクの除外（環境別バケットに入るログを _Default に入れない）
resource "google_logging_project_exclusion" "env" {
  count = var.enable_sinks && var.enable_default_exclusion ? 1 : 0

  name        = "${var.sys}-exclude-env-logs"
  description = "logs routed to env buckets (logsink-verify)"
  filter      = join(" OR ", [for f in values(local.env_filter) : "(${f})"])
}

output "sinks" {
  value = var.enable_sinks ? {
    env_buckets    = { for k, b in google_logging_project_bucket_config.env : k => b.id }
    datadog_topic  = google_pubsub_topic.datadog[0].id
    datadog_sub    = google_pubsub_subscription.datadog[0].id
    datadog_writer = google_logging_project_sink.datadog[0].writer_identity
    env_filter     = local.env_filter
  } : null
}
