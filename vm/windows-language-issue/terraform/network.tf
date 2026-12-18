resource "google_project_service" "services" {
  for_each           = toset(["compute.googleapis.com", "dns.googleapis.com"])
  service            = each.value
  disable_on_destroy = false
}

# 専用 VPC（default VPC には 0.0.0.0/0 の SSH/RDP 許可ルールがあるため使わない）
resource "google_compute_network" "vpc" {
  name                    = "${var.name_prefix}-vpc"
  auto_create_subnetworks = false

  depends_on = [google_project_service.services]
}

# 閉域：Cloud NAT なし、外部 IP なし。
# 限定公開の Google アクセス（PGA）は、KMS（ライセンス認証）と GCS（ISO の取得）のために有効にする
resource "google_compute_subnetwork" "subnet" {
  name                     = "${var.name_prefix}-subnet"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true
}

# *.googleapis.com を private.googleapis.com（199.36.153.8/30）に向ける。
# 外向きのファイアウォールで、許可するのをこの 4 つの IP だけにできる（公開 IP の Google API の範囲は固定でないため）
resource "google_dns_managed_zone" "googleapis" {
  name        = "${var.name_prefix}-googleapis"
  dns_name    = "googleapis.com."
  description = "PGA: private.googleapis.com"
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = google_compute_network.vpc.id
    }
  }

  depends_on = [google_project_service.services]
}

resource "google_dns_record_set" "private_googleapis" {
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "private.googleapis.com."
  type         = "A"
  ttl          = 300
  rrdatas      = ["199.36.153.8", "199.36.153.9", "199.36.153.10", "199.36.153.11"]
}

resource "google_dns_record_set" "wildcard_googleapis" {
  managed_zone = google_dns_managed_zone.googleapis.name
  name         = "*.googleapis.com."
  type         = "CNAME"
  ttl          = 300
  rrdatas      = ["private.googleapis.com."]
}

# ---- Ingress：IAP 経由の SSH（CLI 作業）と RDP（画面の確認）だけ ----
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

# ---- Egress：Google API（private.googleapis.com）と KMS だけ許可し、ほかは拒否 ----
resource "google_compute_firewall" "allow_private_googleapis_egress" {
  name               = "${var.name_prefix}-allow-private-googleapis-egress"
  network            = google_compute_network.vpc.id
  direction          = "EGRESS"
  priority           = 1000
  destination_ranges = ["199.36.153.8/30"]

  allow {
    protocol = "tcp"
    ports    = ["443"]
  }
}

# Windows のライセンス認証（kms.windows.googlecloud.com）
resource "google_compute_firewall" "allow_kms_egress" {
  name               = "${var.name_prefix}-allow-kms-egress"
  network            = google_compute_network.vpc.id
  direction          = "EGRESS"
  priority           = 1000
  destination_ranges = ["35.190.247.13/32"]

  allow {
    protocol = "tcp"
    ports    = ["1688"]
  }
}

# それ以外の外向き（Windows Update、Microsoft のサーバなど）は拒否する。
# メタデータサーバ（169.254.169.254：DNS、NTP、GCE エージェント）はファイアウォールの対象外
resource "google_compute_firewall" "deny_all_egress" {
  name               = "${var.name_prefix}-deny-all-egress"
  network            = google_compute_network.vpc.id
  direction          = "EGRESS"
  priority           = 65000
  destination_ranges = ["0.0.0.0/0"]

  deny {
    protocol = "all"
  }
}
