output "names" {
  value = {
    vms             = [for v in google_compute_instance.vm : v.name]
    data_disk       = google_compute_disk.data.name
    subnet          = google_compute_subnetwork.main.name
    forwarding_rule = google_compute_forwarding_rule.web.name
    instance_groups = [for ig in google_compute_instance_group.web : ig.name]
    lb_vip          = local.lb_vip
    scheduler_jobs  = [for j in google_cloud_scheduler_job.vm : j.name]
    certificates = {
      for k, c in google_certificate_manager_certificate.this :
      c.name => tls_self_signed_cert.cert[k].validity_end_time
    }
    ca_pool = var.enable_cas ? google_privateca_ca_pool.this[0].name : null
  }
}
