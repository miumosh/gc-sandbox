resource "google_project_service" "compute" {
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

# 専用 VPC（default VPC には 0.0.0.0/0 の SSH/RDP 許可ルールがあるため使わない）
resource "google_compute_network" "vpc" {
  name                    = "${var.name_prefix}-vpc"
  auto_create_subnetworks = false

  depends_on = [google_project_service.compute]
}

resource "google_compute_subnetwork" "svc" {
  name          = "${var.name_prefix}-svc-subnet"
  region        = var.region
  network       = google_compute_network.vpc.id
  ip_cidr_range = var.svc_cidr
  # RHUI に限定公開の Google アクセスで届くかも検証するため有効にしておく
  private_ip_google_access = true
}

resource "google_compute_subnetwork" "client" {
  name                     = "${var.name_prefix}-client-subnet"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = var.client_cidr
  private_ip_google_access = false # 閉域
}

# Cloud NAT は svc サブネットだけに適用（クライアントはインターネットに出られない）
resource "google_compute_router" "router" {
  name    = "${var.name_prefix}-router"
  region  = var.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "${var.name_prefix}-nat"
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.svc.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# ---- Ingress ----
# IAP 経由の SSH（全 VM）
resource "google_compute_firewall" "allow_iap_ssh" {
  name          = "${var.name_prefix}-allow-iap-ssh"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# クライアント → Yum(httpd:80) / Squid(3128)
resource "google_compute_firewall" "allow_client_to_yum" {
  name          = "${var.name_prefix}-allow-client-to-yum"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = [var.client_cidr]
  target_tags   = ["${var.name_prefix}-yum"]

  allow {
    protocol = "tcp"
    ports    = ["80", "3128"]
  }
}

# ---- Egress（クライアントを閉域にする） ----
# VPC 内への通信だけ許可し、それ以外の外向き通信は拒否する。
# メタデータサーバ（169.254.169.254）はファイアウォールの対象外なので影響しない。
resource "google_compute_firewall" "client_allow_internal_egress" {
  name               = "${var.name_prefix}-client-allow-internal-egress"
  network            = google_compute_network.vpc.id
  direction          = "EGRESS"
  priority           = 1000
  destination_ranges = [var.svc_cidr, var.client_cidr]
  target_tags        = ["${var.name_prefix}-client"]

  allow {
    protocol = "all"
  }
}

resource "google_compute_firewall" "client_deny_all_egress" {
  name               = "${var.name_prefix}-client-deny-all-egress"
  network            = google_compute_network.vpc.id
  direction          = "EGRESS"
  priority           = 65000
  destination_ranges = ["0.0.0.0/0"]
  target_tags        = ["${var.name_prefix}-client"]

  deny {
    protocol = "all"
  }
}
