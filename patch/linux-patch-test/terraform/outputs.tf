output "yum_ip" {
  value = google_compute_instance.yum.network_interface[0].network_ip
}

output "client_ips" {
  value = { for k, v in google_compute_instance.client : v.name => v.network_interface[0].network_ip }
}

output "ssh_example" {
  value = "ssh -i <key> -o ProxyCommand='gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=${var.zone}' ${var.ssh_user}@${google_compute_instance.yum.name}"
}
