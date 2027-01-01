terraform {
  required_version = ">= 1.5"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 6.0, < 10.2"
    }
  }
}

# In OCI Resource Manager the provider signs in as you: no API key to create or store.
provider "oci" {
  region = var.region
}
