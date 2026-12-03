# SCC（プロジェクトレベル）で、Cloud Logging にどんなログが出るかを確かめる最小構成
#   1. SCC の設定変更（ミュートルールの作成など）  → Admin Activity（ADMIN_WRITE）。設定不要で _Required に入る想定
#   2. 通知設定（Pub/Sub 連携）の作成・変更        → Data Access（DATA_WRITE）。下の監査設定が無いと記録されない想定
#   3. 検出結果（Findings）そのもの               → ログではない。Pub/Sub 通知で受け取る

locals {
  p = "${var.sys}-${var.env}"
}

resource "google_project_service" "this" {
  for_each = toset([
    "securitycenter.googleapis.com",
    "securitycentermanagement.googleapis.com",
    "pubsub.googleapis.com",
  ])

  service            = each.value
  disable_on_destroy = false
}

# SCC の Data Access 監査ログ: DATA_WRITE だけ有効化（ミュート・状態変更・通知設定の変更）
#   DATA_READ（ListFindings など）は閲覧でも大量に出るので有効化しない
resource "google_project_iam_audit_config" "securitycenter" {
  project = var.project_id
  service = "securitycenter.googleapis.com"

  audit_log_config {
    log_type = "DATA_WRITE"
  }
}

# Findings の通知先
resource "google_pubsub_topic" "scc_findings" {
  name = "${local.p}-scc-findings"

  depends_on = [google_project_service.this]
}

# 通知の中身を gcloud で確認するための pull サブスクリプション
resource "google_pubsub_subscription" "scc_findings" {
  name                       = "${local.p}-scc-findings-sub"
  topic                      = google_pubsub_topic.scc_findings.id
  message_retention_duration = "604800s" # 7 日
  ack_deadline_seconds       = 60
  expiration_policy {
    ttl = "" # 自動削除しない
  }
}

# 通知設定（プロジェクト）。作成時に SCC のサービスエージェントへ topic の Publisher が付与される想定
#   【要確認】組織のドメイン制限（iam.allowedPolicyMemberDomains）でこの付与が拒否されないか
resource "google_scc_v2_project_notification_config" "findings" {
  config_id    = "${local.p}-scc-notify-01"
  project      = var.project_id
  location     = "global"
  description  = "SCC findings to Pub/Sub (logsink-verify)"
  pubsub_topic = google_pubsub_topic.scc_findings.id

  streaming_config {
    filter = "state=\"ACTIVE\""
  }

  depends_on = [google_project_iam_audit_config.securitycenter]
}

# ミュートルール（プロジェクト）。作成・削除で Admin Activity が出るかを見る
resource "google_scc_v2_project_mute_config" "test" {
  mute_config_id = "${local.p}-scc-mute-01"
  project        = var.project_id
  location       = "global"
  description    = "mute test (logsink-verify)"
  filter         = "category=\"OPEN_TELNET_PORT\""
  type           = "STATIC"

  depends_on = [google_project_service.this]
}
