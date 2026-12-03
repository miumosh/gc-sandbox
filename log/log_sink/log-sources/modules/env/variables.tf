variable "project_id" { type = string }
variable "sys" { type = string }
variable "env" { type = string }
variable "region" { type = string }
variable "zones" { type = list(string) }
variable "subnet_cidr" { type = string }
variable "proxy_only_cidr" { type = string }
variable "enable_cas" { type = bool }
variable "enable_test_traffic" { type = bool }
variable "machine_type" { type = string }
variable "scheduler_time_zone" { type = string }
variable "cert_validity_hours" { type = map(number) }

locals {
  p = "${var.sys}-${var.env}" # 例: demo-h / demo-d

  # VM 名: <p>-<役割>-<連番>。OS ディスクはインスタンス名と同じ名前になる
  vms = {
    "web-01"   = { zone = var.zones[0], ip = cidrhost(var.subnet_cidr, 11), role = "web" }
    "web-02"   = { zone = var.zones[1], ip = cidrhost(var.subnet_cidr, 12), role = "web" }
    "batch-01" = { zone = var.zones[0], ip = cidrhost(var.subnet_cidr, 21), role = "batch" }
  }

  lb_vip = cidrhost(var.subnet_cidr, 100)
}
