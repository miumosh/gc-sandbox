locals {
  vm_name   = "${var.name_prefix}-win"
  disk_name = "${var.name_prefix}-win-boot"
}

# ブートディスクを VM と分けて管理し、スナップショットから作り直せるようにする
resource "google_compute_disk" "boot" {
  name = local.disk_name
  zone = var.zone
  type = var.boot_disk_type
  size = var.boot_disk_gb

  image    = var.restore_snapshot == null ? var.image : null
  snapshot = var.restore_snapshot == null ? null : "projects/${var.project_id}/global/snapshots/${local.vm_name}-${var.restore_snapshot}"

  depends_on = [google_project_service.services]
}

resource "google_compute_instance" "win" {
  name         = local.vm_name
  zone         = var.zone
  machine_type = var.machine_type
  tags         = ["${var.name_prefix}-win"]

  desired_status = var.vm_running ? "RUNNING" : "TERMINATED"

  boot_disk {
    source      = google_compute_disk.boot.self_link
    auto_delete = false # ディスクは google_compute_disk で管理する
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id
    # 外部 IP なし、Cloud NAT なし（閉域）
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  # 画面のスクリーンショット（gcloud compute instances get-screenshot）で、メモ帳の表示を確認するため
  enable_display = true

  service_account {
    email  = google_service_account.vm.email
    scopes = ["https://www.googleapis.com/auth/devstorage.read_only"]
  }

  metadata = {
    # OS Login は gmail アカウントでは使えない（組織のドメイン制限）ため、メタデータの鍵で SSH する
    enable-oslogin         = "FALSE"
    block-project-ssh-keys = "TRUE"
    enable-windows-ssh     = "TRUE"
    ssh-keys               = "${var.admin_user}:${trimspace(file(pathexpand(var.ssh_public_key_path)))}"

    # 初回起動（sysprep の specialize）で 1 回だけ：自動更新を止める（閉域なので届かないが、本番と条件を合わせる）
    sysprep-specialize-script-ps1 = file("${path.module}/specialize.ps1")

    # 毎回の起動時：OS 標準の OpenSSH Server を起動し、鍵を登録する（../../../patch/win-2025-latest-patch と同じ）
    windows-startup-script-ps1 = file("${path.module}/startup.ps1")
  }

  allow_stopping_for_update = true

  lifecycle {
    # ディスクを作り直したら VM も作り直す
    replace_triggered_by = [google_compute_disk.boot.id]
    # gcloud compute reset-windows-password が書き込む鍵は Terraform の差分にしない
    ignore_changes = [metadata["windows-keys"]]
  }

  depends_on = [
    google_compute_firewall.allow_kms_egress,
    google_compute_firewall.allow_private_googleapis_egress,
    google_dns_record_set.wildcard_googleapis,
  ]
}

# スナップショット（VM を止めてから取る。README §5）
resource "google_compute_snapshot" "snap" {
  for_each = toset(var.snapshots)

  name = "${local.vm_name}-${each.value}"
  # 参照ではなく名前で指定する。ディスクを作り直しても、取ったスナップショットが作り直されないように
  source_disk       = "projects/${var.project_id}/zones/${var.zone}/disks/${local.disk_name}"
  zone              = var.zone
  storage_locations = [var.region]

  lifecycle {
    ignore_changes = [source_disk]
  }

  depends_on = [google_compute_disk.boot]
}
