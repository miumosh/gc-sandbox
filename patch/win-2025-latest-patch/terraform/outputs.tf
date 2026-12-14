output "vm_name" {
  value = google_compute_instance.win.name
}

output "internal_ip" {
  value = google_compute_instance.win.network_interface[0].network_ip
}

output "snapshot" {
  value = try(google_compute_snapshot.pre_patch[0].name, null)
}

output "rdp_tunnel" {
  value = "gcloud compute start-iap-tunnel ${google_compute_instance.win.name} 3389 --local-host-port=localhost:13389 --zone=${var.zone}"
}
