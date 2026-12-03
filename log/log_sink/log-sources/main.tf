module "env" {
  source   = "./modules/env"
  for_each = var.envs

  project_id          = var.project_id
  sys                 = var.sys
  env                 = each.key
  region              = each.value.region
  zones               = each.value.zones
  subnet_cidr         = each.value.subnet_cidr
  proxy_only_cidr     = each.value.proxy_only_subnet_cidr
  enable_cas          = each.value.enable_cas
  enable_test_traffic = each.value.enable_test_traffic
  machine_type        = var.machine_type
  scheduler_time_zone = var.scheduler_time_zone
  cert_validity_hours = var.cert_validity_hours

  depends_on = [google_project_service.this]
}
