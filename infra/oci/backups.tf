data "oci_objectstorage_namespace" "this" {
  compartment_id = var.tenancy_ocid
}

# Private bucket for the nightly pg_dump (deploy/bin/backup.sh).
resource "oci_objectstorage_bucket" "backups" {
  compartment_id = var.compartment_ocid
  namespace      = data.oci_objectstorage_namespace.this.namespace
  name           = "pitwall-backups"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"
  versioning     = "Disabled"
}

# The bucket deletes old backups by itself; Object Storage needs permission to do that.
resource "oci_identity_policy" "lifecycle" {
  compartment_id = var.compartment_ocid
  name           = "pitwall-backups-lifecycle"
  description    = "Lets Object Storage delete Pit Wall backups older than the retention period."
  statements = [
    "Allow service objectstorage-${var.region} to manage object-family in ${local.policy_scope}",
  ]
}

resource "oci_objectstorage_object_lifecycle_policy" "backups" {
  namespace = data.oci_objectstorage_namespace.this.namespace
  bucket    = oci_objectstorage_bucket.backups.name

  rules {
    name        = "delete-old-backups"
    action      = "DELETE"
    is_enabled  = true
    target      = "objects"
    time_amount = var.backup_retention_days
    time_unit   = "DAYS"
  }

  depends_on = [oci_identity_policy.lifecycle]
}

# A write-only link: the VM can upload new backups with it, but cannot list, read or delete
# any. No OCI credentials live on the VM.
resource "oci_objectstorage_preauthrequest" "backup_upload" {
  namespace    = data.oci_objectstorage_namespace.this.namespace
  bucket       = oci_objectstorage_bucket.backups.name
  name         = "pitwall-vm-upload"
  access_type  = "AnyObjectWrite"
  time_expires = var.backup_link_expires
}

locals {
  # A policy says "in tenancy" for the root compartment, "in compartment id ..." otherwise.
  policy_scope   = var.compartment_ocid == var.tenancy_ocid ? "tenancy" : "compartment id ${var.compartment_ocid}"
  backup_par_url = "https://objectstorage.${var.region}.oraclecloud.com${oci_objectstorage_preauthrequest.backup_upload.access_uri}"
}
