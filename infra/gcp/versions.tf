terraform {
  # import blocks with for_each need 1.7; Cloud Shell has a newer Terraform.
  required_version = ">= 1.7"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0, < 8.13"
    }
  }

  # Made once with the command in README.md (the bucket cannot be made by this config).
  backend "gcs" {
    bucket = "pitwall-519410-tfstate"
    prefix = "gcp"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  # The budget API needs a project to bill the calls to when you sign in as yourself.
  user_project_override = true
  billing_project       = var.project_id
}
