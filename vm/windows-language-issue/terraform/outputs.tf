output "vm_name" {
  value = google_compute_instance.win.name
}

output "internal_ip" {
  value = google_compute_instance.win.network_interface[0].network_ip
}

output "bucket" {
  value = "gs://${google_storage_bucket.lof.name}"
}

output "snapshots" {
  value = [for s in google_compute_snapshot.snap : s.name]
}

output "rdp_tunnel" {
  value = "gcloud compute start-iap-tunnel ${google_compute_instance.win.name} 3389 --local-host-port=localhost:13389 --zone=${var.zone}"
}
