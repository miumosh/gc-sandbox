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
