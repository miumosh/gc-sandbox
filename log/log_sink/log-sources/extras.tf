# 追加検証（h = 東京のみ）: Cloud KMS（CMEK）、MIG（自動修復）、Backup and DR、グローバル証明書
#   資料の一覧 No.13（Backup and DR）、No.21（MIG）、No.22（KMS）、No.23（証明書の期限）
#   enable_extras = false で全部消える（ただし KMS のキーリングは GCP の仕様で削除できない。README 参照）

variable "enable_extras" {
  type    = bool
  default = true
}

locals {
  xp     = "${var.sys}-h"
  xr     = var.envs["h"].region
  xzones = var.envs["h"].zones
  xn     = var.enable_extras ? 1 : 0
}

resource "google_project_service" "extras" {
  for_each = var.enable_extras ? toset(["cloudkms.googleapis.com", "backupdr.googleapis.com"]) : toset([])

  service            = each.value
  disable_on_destroy = false
}

locals {
  # データソースにすると module の変更待ちで apply 時まで値が決まらないので、名前から組み立てる
  x_subnet = "projects/${var.project_id}/regions/${local.xr}/subnetworks/${local.xp}-subnet-01"
  x_batch  = "projects/${var.project_id}/zones/${local.xzones[0]}/instances/${local.xp}-batch-01"
  x_web02  = "projects/${var.project_id}/zones/${local.xzones[1]}/instances/${local.xp}-web-02"
}

# ---------------------------------------------------------------------------
# Cloud KMS（一覧 No.22）
#   管理操作 → Admin Activity、暗号化・復号 → Data Access（DATA_READ / DATA_WRITE、有効化が必要）
#   CMEK のディスクを作って VM に付けると、Compute Engine のサービスエージェントが Encrypt / Decrypt を呼ぶ
# ---------------------------------------------------------------------------

resource "google_project_iam_audit_config" "kms" {
  count   = local.xn
  project = var.project_id
  service = "cloudkms.googleapis.com"

  audit_log_config { log_type = "ADMIN_READ" }
  audit_log_config { log_type = "DATA_READ" }
  audit_log_config { log_type = "DATA_WRITE" }
}

resource "google_kms_key_ring" "h" {
  count    = local.xn
  name     = "${local.xp}-kms-ring-01"
  location = local.xr

  depends_on = [google_project_service.extras]
}

resource "google_kms_crypto_key" "disk" {
  count                      = local.xn
  name                       = "${local.xp}-kms-key-01"
  key_ring                   = google_kms_key_ring.h[0].id
  destroy_scheduled_duration = "86400s" # 最短 24 時間。destroy 時はキーバージョンが「破棄予定」になる
}

resource "google_kms_crypto_key_iam_member" "compute_agent" {
  count         = local.xn
  crypto_key_id = google_kms_crypto_key.disk[0].id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:service-${data.google_project.this.number}@compute-system.iam.gserviceaccount.com"
}

resource "google_compute_disk" "cmek" {
  count = local.xn
  name  = "${local.xp}-cmek-disk-01"
  zone  = local.xzones[1]
  type  = "pd-standard"
  size  = 10

  disk_encryption_key {
    kms_key_self_link = google_kms_crypto_key.disk[0].id
  }

  depends_on = [google_kms_crypto_key_iam_member.compute_agent, google_project_iam_audit_config.kms]
}

# batch-01（バックアップ対象）に付けると「CMEK のディスクを持つ VM は CMEK 対応でないボールトにバックアップできない」で失敗するので web-02 に付ける
resource "google_compute_attached_disk" "cmek" {
  count    = local.xn
  disk     = google_compute_disk.cmek[0].id
  instance = local.x_web02

  depends_on = [module.env]
}

# ---------------------------------------------------------------------------
# MIG（一覧 No.21）: リージョン MIG ＋ アプリのヘルスチェックによる自動修復
#   自動修復 → System Event（compute.instances.repair.recreateInstance）
#   ヘルス状態の変化 → compute.googleapis.com/instance_group_manager_events
#   専用のタグとファイアウォールルールにして、ルールを無効化すると MIG だけ UNHEALTHY になるようにする
# ---------------------------------------------------------------------------

resource "google_compute_firewall" "mig_hc" {
  count   = local.xn
  name    = "${local.xp}-fw-allow-mig-hc"
  network = "${local.xp}-vpc"

  direction     = "INGRESS"
  source_ranges = ["130.211.0.0/22", "35.191.0.0/16"]
  target_tags   = ["${local.xp}-mig"]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }

  log_config { metadata = "INCLUDE_ALL_METADATA" }

  depends_on = [module.env]
}

resource "google_compute_health_check" "mig" {
  count               = local.xn
  name                = "${local.xp}-mig-hc-01"
  check_interval_sec  = 10
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 3

  http_health_check { port = 80 }

  log_config { enable = true }
}

resource "google_compute_instance_template" "mig" {
  count        = local.xn
  name_prefix  = "${local.xp}-mig-tmpl-"
  machine_type = var.machine_type
  tags         = ["${local.xp}-mig"]

  disk {
    source_image = "debian-cloud/debian-12"
    disk_size_gb = 10
    disk_type    = "pd-standard"
  }

  network_interface {
    subnetwork = local.x_subnet
  }

  metadata = {
    startup-script = "#!/bin/bash\nmkdir -p /srv && echo ok > /srv/index.html && cd /srv && nohup python3 -m http.server 80 >/dev/null 2>&1 &"
  }

  service_account {
    email  = "${local.xp}-vm-sa@${var.project_id}.iam.gserviceaccount.com"
    scopes = ["cloud-platform"]
  }

  lifecycle { create_before_destroy = true }

  depends_on = [module.env]
}

resource "google_compute_region_instance_group_manager" "mig" {
  count                     = local.xn
  name                      = "${local.xp}-mig-01"
  region                    = local.xr
  base_instance_name        = "${local.xp}-mig"
  target_size               = 1
  distribution_policy_zones = local.xzones

  version {
    instance_template = google_compute_instance_template.mig[0].self_link_unique
  }

  auto_healing_policies {
    health_check      = google_compute_health_check.mig[0].id
    initial_delay_sec = 120
  }
}

# ---------------------------------------------------------------------------
# Backup and DR（一覧 No.13）: バックアップボールト ＋ バックアッププラン ＋ VM（batch-01）の関連付け
#   ジョブログ → backupdr.googleapis.com/bdr_backup_plan_jobs（resource.type = backupdr.googleapis.com/BackupPlan の想定）
#   ボールトは「最小強制保持期間」が過ぎるまでバックアップを消せない → 1 日にする（destroy は作成から 1 日後以降）
# ---------------------------------------------------------------------------

resource "google_backup_dr_backup_vault" "h" {
  count                                      = local.xn
  location                                   = local.xr
  backup_vault_id                            = "${local.xp}-bkdr-vault-01"
  backup_minimum_enforced_retention_duration = "86400s"
  ignore_inactive_datasources                = true
  ignore_backup_plan_references              = true
  allow_missing                              = true

  depends_on = [google_project_service.extras]
}

resource "google_project_iam_member" "bkdr_vault_agent" {
  count   = local.xn
  project = var.project_id
  role    = "roles/backupdr.computeEngineOperator"
  member  = "serviceAccount:${google_backup_dr_backup_vault.h[0].service_account}"
}

resource "google_backup_dr_backup_plan" "h" {
  count          = local.xn
  location       = local.xr
  backup_plan_id = "${local.xp}-bkdr-plan-01"
  resource_type  = "compute.googleapis.com/Instance"
  backup_vault   = google_backup_dr_backup_vault.h[0].id

  backup_rules {
    rule_id               = "daily"
    backup_retention_days = 1

    standard_schedule {
      recurrence_type = "DAILY"
      time_zone       = var.scheduler_time_zone

      backup_window {
        start_hour_of_day = 3
        end_hour_of_day   = 9
      }
    }
  }
}

resource "google_backup_dr_backup_plan_association" "batch" {
  count                      = local.xn
  location                   = local.xr
  backup_plan_association_id = "${local.xp}-bkdr-bpa-01"
  resource                   = local.x_batch
  resource_type              = "compute.googleapis.com/Instance"
  backup_plan                = google_backup_dr_backup_plan.h[0].name

  depends_on = [google_project_iam_member.bkdr_vault_agent, module.env]
}

# ---------------------------------------------------------------------------
# グローバルの自己管理証明書（一覧 No.23 の比較用。リージョン証明書と期限ログの出方を比べる）
# ---------------------------------------------------------------------------

resource "tls_private_key" "gcert" {
  count       = local.xn
  algorithm   = "ECDSA"
  ecdsa_curve = "P256"
}

resource "tls_self_signed_cert" "gcert" {
  count                 = local.xn
  private_key_pem       = tls_private_key.gcert[0].private_key_pem
  validity_period_hours = 120 # 5 日（cert-03 と同じ）

  subject {
    common_name  = "gcert-01.${local.xp}.example.internal"
    organization = "logsink-verify"
  }

  dns_names    = ["gcert-01.${local.xp}.example.internal"]
  allowed_uses = ["digital_signature", "key_encipherment", "server_auth"]
}

resource "google_certificate_manager_certificate" "global" {
  count = local.xn
  name  = "${local.xp}-gcert-01"

  self_managed {
    pem_certificate = tls_self_signed_cert.gcert[0].cert_pem
    pem_private_key = tls_private_key.gcert[0].private_key_pem
  }
}

output "extras" {
  value = var.enable_extras ? {
    kms_key       = google_kms_crypto_key.disk[0].id
    cmek_disk     = google_compute_disk.cmek[0].name
    mig           = google_compute_region_instance_group_manager.mig[0].name
    bkdr_vault    = google_backup_dr_backup_vault.h[0].backup_vault_id
    bkdr_plan     = google_backup_dr_backup_plan.h[0].backup_plan_id
    bkdr_bpa      = google_backup_dr_backup_plan_association.batch[0].backup_plan_association_id
    global_cert   = google_certificate_manager_certificate.global[0].name
    gcert_expires = tls_self_signed_cert.gcert[0].validity_end_time
  } : null
}
