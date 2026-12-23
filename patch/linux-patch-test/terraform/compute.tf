locals {
  common_metadata = {
    # OS Login は gmail アカウントでは使えない（組織のドメイン制限）ため、メタデータの鍵でログインする
    enable-oslogin         = "FALSE"
    block-project-ssh-keys = "TRUE"
    ssh-keys               = "${var.ssh_user}:${trimspace(file(pathexpand(var.ssh_public_key_path)))}"
  }
}

# ---------------- Yum / Squid サーバ（RHEL 8） ----------------
resource "google_compute_instance" "yum" {
  name         = "${var.name_prefix}-yum"
  zone         = var.zone
  machine_type = var.yum_machine_type
  tags         = ["${var.name_prefix}-yum"]

  boot_disk {
    initialize_params {
      image = var.image_rhel8
      size  = var.yum_boot_disk_gb
      type  = var.yum_boot_disk_type
    }
  }


  network_interface {
    subnetwork = google_compute_subnetwork.svc.id
    network_ip = var.yum_ip
    # 外部 IP なし（RHUI へは Cloud NAT 経由）
  }

  shielded_instance_config {
    enable_secure_boot = true
  }

  # サービスアカウントなし（GCP API は使わない）
  metadata = local.common_metadata

  allow_stopping_for_update = true
}

# ---------------- クライアント ----------------
locals {
  clients = {
    rhel8   = var.image_rhel8
    rhel102 = var.image_rhel102
  }
}

resource "google_compute_instance" "client" {
  for_each = local.clients

  name         = "${var.name_prefix}-cli-${each.key}"
  zone         = var.zone
  machine_type = var.client_machine_type
  tags         = ["${var.name_prefix}-client"]

  boot_disk {
    initialize_params {
      image = each.value
      size  = 20
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.client.id
  }

  shielded_instance_config {
    enable_secure_boot = true
  }

  metadata = local.common_metadata

  allow_stopping_for_update = true

  depends_on = [google_compute_router_nat.nat]
}

# ---------------- 標準版 RHEL 10（一時。eus-to-rhui.md の検証用） ----------------
# RHUI の標準（非 EUS）の証明書と repo 定義を取り出すために作る。
# svc サブネットに置く（Cloud NAT で RHUI に届く。比較のため自分でも RHUI を使う）。
resource "google_compute_instance" "rhel10_std" {
  count        = var.create_rhel10_std ? 1 : 0
  name         = "${var.name_prefix}-rhel10-std"
  zone         = var.zone
  machine_type = var.client_machine_type

  boot_disk {
    initialize_params {
      image = var.image_rhel10_std
      size  = 20
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.svc.id
  }

  shielded_instance_config {
    enable_secure_boot = true
  }

  metadata = local.common_metadata

  allow_stopping_for_update = true

  depends_on = [google_compute_router_nat.nat]
}
