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

# WSUS 用サブネット（拠点ごと）。Cloud NAT で Microsoft Update に出る
resource "google_compute_subnetwork" "wsus" {
  for_each = var.sites

  name                     = "${var.name_prefix}-${each.key}-wsus-subnet"
  region                   = each.value.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = each.value.wsus_cidr
  private_ip_google_access = true
}

# DC とクライアント用サブネット（拠点ごと）。閉域：NAT なし、外向きは VPC 内と KMS だけ
# 限定公開の Google アクセスは、外部 IP のない Windows が KMS（ライセンス認証）に届くために有効にする。
# Google API への通信は外向きのファイアウォールで拒否するので、閉域の条件は崩れない
resource "google_compute_subnetwork" "srv" {
  for_each = var.sites

  name                     = "${var.name_prefix}-${each.key}-srv-subnet"
  region                   = each.value.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = each.value.srv_cidr
  private_ip_google_access = true
}

# Cloud NAT はリージョンごと。WSUS のサブネットだけに適用する
resource "google_compute_router" "router" {
  for_each = var.sites

  name    = "${var.name_prefix}-${each.key}-router"
  region  = each.value.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  for_each = var.sites

  name                               = "${var.name_prefix}-${each.key}-nat"
  router                             = google_compute_router.router[each.key].name
  region                             = each.value.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.wsus[each.key].id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}

# ---- Ingress ----
# IAP 経由の SSH（CLI での設定）と RDP（画面での確認）
resource "google_compute_firewall" "allow_iap" {
  name          = "${var.name_prefix}-allow-iap-ssh-rdp"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]

  allow {
    protocol = "tcp"
    ports    = ["22", "3389"]
  }
}

# VPC 内は全部許可する。AD（DNS、Kerberos、LDAP、SMB、RPC の動的ポートなど）、
# DC 間の複製（東京⇔大阪）、WSUS の 8530 を個別に書くと検証の本題から外れるため
resource "google_compute_firewall" "allow_internal" {
  name          = "${var.name_prefix}-allow-internal"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = [var.vpc_cidr]

  allow {
    protocol = "all"
  }
}

# ---- Egress（DC とクライアントを閉域にする） ----
resource "google_compute_firewall" "closed_allow_internal_egress" {
  name               = "${var.name_prefix}-closed-allow-internal-egress"
  network            = google_compute_network.vpc.id
  direction          = "EGRESS"
  priority           = 1000
  destination_ranges = [var.vpc_cidr]
  target_tags        = ["${var.name_prefix}-closed"]

  allow {
    protocol = "all"
  }
}

# Windows のライセンス認証（kms.windows.googlecloud.com）
resource "google_compute_firewall" "closed_allow_kms_egress" {
  name               = "${var.name_prefix}-closed-allow-kms-egress"
  network            = google_compute_network.vpc.id
  direction          = "EGRESS"
  priority           = 1000
  destination_ranges = ["35.190.247.13/32"]
  target_tags        = ["${var.name_prefix}-closed"]

  allow {
    protocol = "tcp"
    ports    = ["1688"]
  }
}

# それ以外の外向きは拒否する。メタデータサーバ（169.254.169.254：DNS、NTP、GCE エージェント）は
# ファイアウォールの対象外なので影響しない
resource "google_compute_firewall" "closed_deny_all_egress" {
  name               = "${var.name_prefix}-closed-deny-all-egress"
  network            = google_compute_network.vpc.id
  direction          = "EGRESS"
  priority           = 65000
  destination_ranges = ["0.0.0.0/0"]
  target_tags        = ["${var.name_prefix}-closed"]

  deny {
    protocol = "all"
  }
}
