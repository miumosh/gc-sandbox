resource "google_compute_network" "vpc" {
  name                    = "${local.p}-vpc"
  auto_create_subnetworks = false
}

# [一覧No.5] VPC Flow Logs → resource.type="gce_subnetwork", subnetwork_name で区分
resource "google_compute_subnetwork" "main" {
  name                     = "${local.p}-subnet-01"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 1.0
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# 内部 ALB（Envoy）用。ログは出さない
resource "google_compute_subnetwork" "proxy_only" {
  name          = "${local.p}-proxy-subnet-01"
  region        = var.region
  network       = google_compute_network.vpc.id
  ip_cidr_range = var.proxy_only_cidr
  purpose       = "REGIONAL_MANAGED_PROXY"
  role          = "ACTIVE"
}

# [一覧No.6] Firewall Rules Logging → log_id("compute.googleapis.com/firewall")
locals {
  firewall_rules = {
    "allow-health-check" = {
      action   = "allow"
      priority = 1000
      sources  = ["35.191.0.0/16", "130.211.0.0/22"]
      tags     = ["${local.p}-web"]
      ports    = ["80"]
    }
    "allow-proxy" = {
      action   = "allow"
      priority = 1000
      sources  = [var.proxy_only_cidr]
      tags     = ["${local.p}-web"]
      ports    = ["80"]
    }
    "allow-iap-ssh" = {
      action   = "allow"
      priority = 1000
      sources  = ["35.235.240.0/20"]
      tags     = ["${local.p}-web", "${local.p}-batch"]
      ports    = ["22"]
    }
    # DENIED のログを出すための明示的な拒否ルール（暗黙の拒否はログに出ない）
    "deny-8080" = {
      action   = "deny"
      priority = 900
      sources  = [var.subnet_cidr]
      tags     = ["${local.p}-web"]
      ports    = ["8080"]
    }
  }
}

resource "google_compute_firewall" "this" {
  for_each = local.firewall_rules

  name          = "${local.p}-fw-${each.key}"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  priority      = each.value.priority
  source_ranges = each.value.sources
  target_tags   = each.value.tags

  dynamic "allow" {
    for_each = each.value.action == "allow" ? [1] : []
    content {
      protocol = "tcp"
      ports    = each.value.ports
    }
  }

  dynamic "deny" {
    for_each = each.value.action == "deny" ? [1] : []
    content {
      protocol = "tcp"
      ports    = each.value.ports
    }
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}
