data "oci_identity_availability_domains" "all" {
  compartment_id = var.tenancy_ocid
}

# The newest Ubuntu 24.04 image for Ampere (arm64).
data "oci_core_images" "ubuntu" {
  compartment_id           = var.compartment_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = "VM.Standard.A1.Flex"
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

resource "oci_core_instance" "pitwall" {
  compartment_id      = var.compartment_ocid
  availability_domain = data.oci_identity_availability_domains.all.availability_domains[var.availability_domain_index].name
  display_name        = "pitwall"
  shape               = "VM.Standard.A1.Flex"

  shape_config {
    ocpus         = var.ocpus
    memory_in_gbs = var.memory_gb
  }

  source_details {
    source_type             = "image"
    source_id               = data.oci_core_images.ubuntu.images[0].id
    boot_volume_size_in_gbs = var.boot_volume_gb
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.pitwall.id
    assign_public_ip = true # outbound traffic only: the security list lets nothing in
    hostname_label   = "pitwall"
  }

  metadata = {
    user_data = base64encode(templatefile("${path.module}/cloud-init.yaml", {
      tailscale_auth_key = var.tailscale_auth_key
      repo_url           = var.repo_url
      backup_par_url     = local.backup_par_url
    }))
  }

  # Cloud-init runs once, on the first boot. A newer Ubuntu image or a changed script must
  # not rebuild a running VM (and its data): raise vm_generation to rebuild on purpose.
  lifecycle {
    ignore_changes       = [metadata, source_details[0].source_id]
    replace_triggered_by = [terraform_data.vm_generation]
  }
}

resource "terraform_data" "vm_generation" {
  input = var.vm_generation
}
