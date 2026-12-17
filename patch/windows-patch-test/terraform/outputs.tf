output "vms" {
  description = "VM 名 → 拠点、役割、ゾーン、内部 IP"
  value = {
    for k, v in google_compute_instance.vm : v.name => {
      site = local.vms[k].site
      role = local.vms[k].role
      zone = v.zone
      ip   = v.network_interface[0].network_ip
    }
  }
}
