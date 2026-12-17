locals {
  # VM の一覧：<prefix>-<拠点>-<役割>（例 wsp-h-wsus）。名前は Windows のコンピューター名にもなる
  roles = {
    wsus   = { subnet = "wsus", ip_key = "wsus_ip", closed = false }
    dc     = { subnet = "srv", ip_key = "dc_ip", closed = true }
    client = { subnet = "srv", ip_key = "client_ip", closed = true }
  }
  vms = merge([
    for site, s in var.sites : {
      for role, r in local.roles : "${site}-${role}" => {
        name   = "${var.name_prefix}-${site}-${role == "client" ? "cli" : role}"
        site   = site
        role   = role
        zone   = s.zone
        subnet = r.subnet == "wsus" ? google_compute_subnetwork.wsus[site].id : google_compute_subnetwork.srv[site].id
        ip     = s[r.ip_key]
        closed = r.closed
      }
    }
  ]...)

  wsus_vms = { for k, v in local.vms : k => v if v.role == "wsus" }
}

# WSUS のコンテンツ用データディスク（W:）
resource "google_compute_disk" "wsus_data" {
  for_each = local.wsus_vms

  name = "${each.value.name}-data"
  zone = each.value.zone
  type = "pd-standard"
  size = var.wsus_data_disk_gb

  depends_on = [google_project_service.compute]
}

resource "google_compute_instance" "vm" {
  for_each = local.vms

  name         = each.value.name
  zone         = each.value.zone
  machine_type = var.machine_types[each.value.role]
  tags         = compact(["${var.name_prefix}-win", "${var.name_prefix}-${each.value.role}", each.value.closed ? "${var.name_prefix}-closed" : ""])

  labels = {
    site = each.value.site # h = 本番、d = 災対
    role = each.value.role
  }

  desired_status = var.vm_running ? "RUNNING" : "TERMINATED"

  boot_disk {
    initialize_params {
      image = var.image
      size  = var.boot_disk_gb
      type  = "pd-balanced"
    }
  }

  dynamic "attached_disk" {
    for_each = each.value.role == "wsus" ? [google_compute_disk.wsus_data[each.key].self_link] : []
    content {
      source      = attached_disk.value
      device_name = "wsus-data"
    }
  }

  network_interface {
    subnetwork = each.value.subnet
    network_ip = each.value.ip # AD の DNS と WSUS の URL に使うので固定する
    # 外部 IP なし
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata = {
    # OS Login は gmail アカウントでは使えない（組織のドメイン制限）ため、メタデータの鍵で SSH する
    enable-oslogin         = "FALSE"
    block-project-ssh-keys = "TRUE"
    enable-windows-ssh     = "TRUE"
    ssh-keys               = "${var.admin_user}:${trimspace(file(pathexpand(var.ssh_public_key_path)))}"

    # 初回起動（sysprep の specialize）で 1 回だけ：自動更新を止める（GPO で上書きされるまでの間）
    sysprep-specialize-script-ps1 = file("${path.module}/specialize.ps1")
    # 毎回の起動時：OS 標準の OpenSSH Server を起動し、鍵を登録する（win-2025-latest-patch で確認した方法）
    windows-startup-script-ps1 = file("${path.module}/startup.ps1")
  }

  # サービスアカウントなし（GCP API は使わない）

  allow_stopping_for_update = true

  lifecycle {
    # gcloud compute reset-windows-password が書き込む鍵は Terraform の差分にしない
    ignore_changes = [metadata["windows-keys"]]
  }

  depends_on = [google_compute_router_nat.nat]
}
