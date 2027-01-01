# Resource Manager fills in tenancy_ocid, compartment_ocid and region from the stack.
variable "tenancy_ocid" {
  type        = string
  description = "Your tenancy (filled in by Resource Manager)."
}

variable "compartment_ocid" {
  type        = string
  description = "The compartment for the VM, network and bucket (filled in by Resource Manager)."
}

variable "region" {
  type        = string
  description = "Your home region; Always Free A1 capacity is only there."
  default     = "eu-amsterdam-1"
}

variable "tailscale_auth_key" {
  type        = string
  sensitive   = true
  description = "A one-off, pre-approved Tailscale auth key (admin console > Settings > Keys). The VM joins your tailnet with it on the first boot; it expires on its own."
}

variable "ocpus" {
  type        = number
  description = "Ampere A1 OCPUs. Always Free allows 2 in total on a free account (4 on Pay As You Go)."
  default     = 2
}

variable "memory_gb" {
  type        = number
  description = "Memory in GB. Always Free allows 12 in total on a free account (24 on Pay As You Go)."
  default     = 12
}

variable "boot_volume_gb" {
  type        = number
  description = "Boot volume size; Always Free covers 200 GB of block storage in total."
  default     = 100
}

variable "availability_domain_index" {
  type        = number
  description = "Which availability domain (0 = the first). Amsterdam has only one, so keep 0 there; in a region with three, 1 or 2 can help when the VM fails with 'Out of host capacity'."
  default     = 0
}

variable "vm_generation" {
  type        = number
  description = "Raise by one to rebuild the VM from scratch (back up first; give a new Tailscale key). Nothing else rebuilds it."
  default     = 1
}

variable "repo_url" {
  type        = string
  description = "The hub repo the VM deploys from."
  default     = "https://github.com/Dawoodikram482/agent-avenger.git"
}

variable "backup_link_expires" {
  type        = string
  description = "When the write-only upload link for backups stops working (RFC 3339). Renew it before then."
  default     = "2028-01-01T00:00:00Z"
}

variable "backup_retention_days" {
  type        = number
  description = "Backups older than this are deleted by the bucket itself."
  default     = 30
}
