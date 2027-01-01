output "vm_name" {
  value       = "pitwall"
  description = "The VM's name in your tailnet: https://pitwall.<your-tailnet>.ts.net once it has joined."
}

output "vm_public_ip" {
  value       = oci_core_instance.pitwall.public_ip
  description = "Only for outbound traffic; nothing can connect to it (no inbound rules)."
}

output "backup_bucket" {
  value = oci_objectstorage_bucket.backups.name
}
