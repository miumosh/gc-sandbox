# [一覧No.8] リージョン内部 ALB（名前は <p>-ilb-<部品>-01）
#   リクエストログ   → resource.type="internal_http_lb_rule"（ラベルは region / forwarding_rule_name 等の想定）
#   ヘルスチェックログ → log_id("compute.googleapis.com/healthchecks"), resource.type="gce_instance_group"

resource "google_compute_address" "lb_vip" {
  name         = "${local.p}-ilb-ip-01"
  region       = var.region
  subnetwork   = google_compute_subnetwork.main.id
  address_type = "INTERNAL"
  address      = local.lb_vip
}

resource "google_compute_region_health_check" "web" {
  name                = "${local.p}-ilb-hc-01"
  region              = var.region
  check_interval_sec  = 5
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 2

  http_health_check {
    port         = 80
    request_path = "/"
  }

  # ヘルス状態の遷移をログに出す
  log_config {
    enable = true
  }
}

resource "google_compute_region_backend_service" "web" {
  name                  = "${local.p}-ilb-bes-01"
  region                = var.region
  load_balancing_scheme = "INTERNAL_MANAGED"
  protocol              = "HTTP"
  port_name             = "http"
  timeout_sec           = 30
  health_checks         = [google_compute_region_health_check.web.id]

  dynamic "backend" {
    for_each = google_compute_instance_group.web
    content {
      group           = backend.value.self_link
      balancing_mode  = "UTILIZATION"
      capacity_scaler = 1.0
    }
  }

  log_config {
    enable      = true
    sample_rate = 1.0
  }
}

resource "google_compute_region_url_map" "web" {
  name            = "${local.p}-ilb-urlmap-01"
  region          = var.region
  default_service = google_compute_region_backend_service.web.id
}

resource "google_compute_region_target_http_proxy" "web" {
  name    = "${local.p}-ilb-proxy-01"
  region  = var.region
  url_map = google_compute_region_url_map.web.id
}

resource "google_compute_forwarding_rule" "web" {
  name                  = "${local.p}-ilb-fr-01"
  region                = var.region
  load_balancing_scheme = "INTERNAL_MANAGED"
  ip_protocol           = "TCP"
  port_range            = "80"
  network               = google_compute_network.vpc.id
  subnetwork            = google_compute_subnetwork.main.id
  ip_address            = google_compute_address.lb_vip.id
  target                = google_compute_region_target_http_proxy.web.id
  network_tier          = "PREMIUM"

  depends_on = [google_compute_subnetwork.proxy_only]
}
