# A network with NO inbound rules at all: nothing on the internet can open a connection to
# the VM. Tailscale only needs outbound traffic, and so do the image pulls and git.
resource "oci_core_vcn" "pitwall" {
  compartment_id = var.compartment_ocid
  display_name   = "pitwall"
  cidr_blocks    = ["10.42.0.0/16"]
  dns_label      = "pitwall"
}

resource "oci_core_internet_gateway" "pitwall" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.pitwall.id
  display_name   = "pitwall"
}

resource "oci_core_route_table" "pitwall" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.pitwall.id
  display_name   = "pitwall"
  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_internet_gateway.pitwall.id
  }
}

resource "oci_core_security_list" "pitwall" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.pitwall.id
  display_name   = "pitwall-outbound-only"

  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
  }
  # No ingress_security_rules: no SSH, no HTTP, nothing. You reach the VM over Tailscale.
}

resource "oci_core_subnet" "pitwall" {
  compartment_id    = var.compartment_ocid
  vcn_id            = oci_core_vcn.pitwall.id
  display_name      = "pitwall"
  cidr_block        = "10.42.1.0/24"
  dns_label         = "vms"
  route_table_id    = oci_core_route_table.pitwall.id
  security_list_ids = [oci_core_security_list.pitwall.id]
}
