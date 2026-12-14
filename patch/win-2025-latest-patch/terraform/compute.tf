locals {
  vm_name       = "${var.name_prefix}-win"
  snapshot_name = "${var.name_prefix}-win-pre-patch"
}

# ブートディスクを VM と分けて管理し、スナップショットから作り直せるようにする
resource "google_compute_disk" "boot" {
  name = "${local.vm_name}-boot"
  zone = var.zone
  type = var.boot_disk_type
  size = var.boot_disk_gb

  image    = var.restore_from_snapshot ? null : var.image
  snapshot = var.restore_from_snapshot ? "projects/${var.project_id}/global/snapshots/${local.snapshot_name}" : null

  depends_on = [google_project_service.compute]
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
    # 外部 IP なし（Catalog へは Cloud NAT 経由）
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

    # 初回起動（sysprep の specialize）で 1 回だけ実行：
    #  - 自動更新を止める（検証中に Windows Update が勝手に最新 LCU を入れるのを防ぐ。スキャンはできる）
    #  - SSH サーバ（google-compute-engine-ssh）が無ければ入れる
    sysprep-specialize-script-ps1 = file("${path.module}/specialize.ps1")

    # 毎回の起動時：OS 標準の OpenSSH Server を起動する（エージェントが起動しないため。startup.ps1 のコメント参照）
    windows-startup-script-ps1 = file("${path.module}/startup.ps1")
  }

  # サービスアカウントなし（GCP API は使わない）

  allow_stopping_for_update = true

  lifecycle {
    # スナップショットからディスクを作り直したら VM も作り直す
    replace_triggered_by = [google_compute_disk.boot.id]
    # gcloud compute reset-windows-password が書き込む鍵は Terraform の差分にしない
    ignore_changes = [metadata["windows-keys"]]
  }

  depends_on = [google_compute_router_nat.nat]
}

# パッチ適用前のスナップショット（VM 停止中に取る。README §4）
resource "google_compute_snapshot" "pre_patch" {
  count = var.create_pre_patch_snapshot ? 1 : 0

  name = local.snapshot_name
  # 参照ではなく名前で指定する。ディスクを作り直してもスナップショットが作り直されないように
  source_disk       = "projects/${var.project_id}/zones/${var.zone}/disks/${local.vm_name}-boot"
  zone              = var.zone
  storage_locations = [var.region]

  lifecycle {
    ignore_changes = [source_disk]
  }

  depends_on = [google_compute_disk.boot]
}
