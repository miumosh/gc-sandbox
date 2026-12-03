# [一覧No.11/12] Compute Engine / Persistent Disk の監査ログ（Admin Activity・System Event）
#   インスタンス名は resource.labels に無いので protoPayload.resourceName で拾う

resource "google_service_account" "vm" {
  account_id   = "${local.p}-vm-sa"
  display_name = "log-sources verify VM SA (${var.env})"
}

resource "google_project_iam_member" "vm_log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.vm.email}"
}

locals {
  # 外部 IP / NAT なしで動くよう、イメージ同梱の python3 で HTTP を返す
  web_startup = <<-EOT
    #!/bin/bash
    set -eu
    mkdir -p /var/www
    echo "ok from $(hostname)" > /var/www/index.html
    cat > /etc/systemd/system/simple-web.service <<'UNIT'
    [Unit]
    After=network-online.target
    [Service]
    WorkingDirectory=/var/www
    ExecStart=/usr/bin/python3 -m http.server 80
    Restart=always
    [Install]
    WantedBy=multi-user.target
    UNIT
    systemctl daemon-reload
    systemctl enable --now simple-web.service
  EOT

  # LB へ 5 秒ごとに HTTP（リクエストログ）、web-01 の 8080 へ 60 秒ごとに接続（Firewall DENIED ログ）
  batch_startup = <<-EOT
    #!/bin/bash
    cat > /etc/systemd/system/test-traffic.service <<'UNIT'
    [Unit]
    After=network-online.target
    [Service]
    ExecStart=/bin/bash -c 'i=0; while true; do curl -s -m 3 -o /dev/null http://${local.lb_vip}/; if [ $((i %% 12)) -eq 0 ]; then curl -s -m 2 -o /dev/null http://${local.vms["web-01"].ip}:8080/; fi; i=$((i+1)); sleep 5; done'
    Restart=always
    [Install]
    WantedBy=multi-user.target
    UNIT
    systemctl daemon-reload
    systemctl enable --now test-traffic.service
  EOT
}

resource "google_compute_instance" "vm" {
  for_each = local.vms

  name         = "${local.p}-${each.key}"
  zone         = each.value.zone
  machine_type = var.machine_type
  tags         = ["${local.p}-${each.value.role}"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.main.id
    network_ip = each.value.ip
  }

  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"]
  }

  shielded_instance_config {
    enable_secure_boot = true
  }

  metadata = {
    enable-oslogin         = "TRUE"
    block-project-ssh-keys = "TRUE"
    startup-script         = each.value.role == "web" ? local.web_startup : (var.enable_test_traffic ? local.batch_startup : "")
  }

  # Scheduler による停止状態を Terraform が戻さないよう desired_status は指定しない
  allow_stopping_for_update = true

  lifecycle {
    ignore_changes = [attached_disk]
  }
}

# データディスク（<p>-web-01-data）。OS ディスク（<p>-web-01）と並べて /disks/ の条件を確かめる
resource "google_compute_disk" "data" {
  name = "${local.p}-web-01-data"
  zone = local.vms["web-01"].zone
  type = "pd-standard"
  size = 10
}

resource "google_compute_attached_disk" "data" {
  disk     = google_compute_disk.data.id
  instance = google_compute_instance.vm["web-01"].id
}

# [一覧No.21] ゾーンごとの非マネージド IG（ヘルスチェックログの resource.type="gce_instance_group"）
resource "google_compute_instance_group" "web" {
  for_each = toset(["web-01", "web-02"])

  name      = "${local.p}-ig-${each.key}"
  zone      = local.vms[each.key].zone
  instances = [google_compute_instance.vm[each.key].self_link]

  named_port {
    name = "http"
    port = 80
  }
}
