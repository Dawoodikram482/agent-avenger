# What demo/gcp-setup.sh in pitwall-ui made for the public demo (PW-29), now as code. The
# import blocks in imports.tf adopt the existing resources, so the first apply changes
# nothing that already works; after that, changes go through this config.
#
# Not here on purpose: the Cloud Run service itself (the demo workflow deploys every new
# image to it, and two owners would fight) and the secrets' values (they never go into
# Terraform state).

locals {
  apis = toset([
    "run.googleapis.com",
    "artifactregistry.googleapis.com",
    "secretmanager.googleapis.com",
    "iamcredentials.googleapis.com",
    "sts.googleapis.com",
    "cloudresourcemanager.googleapis.com",
  ])
  run_sa   = "pitwall-demo-run@${var.project_id}.iam.gserviceaccount.com"
  deployer = "pitwall-deployer@${var.project_id}.iam.gserviceaccount.com"
}

data "google_project" "this" {
  project_id = var.project_id
}

# The six APIs gcp-setup.sh turned on (imported), and the budget API (new).
resource "google_project_service" "apis" {
  for_each           = local.apis
  service            = each.key
  disable_on_destroy = false
}

resource "google_project_service" "budgets" {
  service            = "billingbudgets.googleapis.com"
  disable_on_destroy = false
}

# --- Images ----------------------------------------------------------------------------
resource "google_artifact_registry_repository" "pitwall" {
  location      = var.region
  repository_id = "pitwall"
  format        = "DOCKER"
  description   = "Pit Wall container images"

  cleanup_policy_dry_run = false
  cleanup_policies {
    id     = "keep-latest-3"
    action = "KEEP"
    most_recent_versions {
      keep_count = 3
    }
  }
  cleanup_policies {
    id     = "delete-after-14-days"
    action = "DELETE"
    condition {
      tag_state  = "ANY"
      older_than = "1209600s"
    }
  }
}

# --- Service accounts: one the demo runs as, one GitHub deploys with --------------------
resource "google_service_account" "run" {
  account_id   = "pitwall-demo-run"
  display_name = "Pit Wall demo (runtime)"
}

resource "google_service_account" "deployer" {
  account_id   = "pitwall-deployer"
  display_name = "Pit Wall deployer (GitHub Actions)"
}

resource "google_project_iam_member" "deployer_run_admin" {
  project = var.project_id
  role    = "roles/run.admin"
  member  = "serviceAccount:${local.deployer}"
}

resource "google_artifact_registry_repository_iam_member" "deployer_writer" {
  location   = var.region
  repository = google_artifact_registry_repository.pitwall.name
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${local.deployer}"
}

resource "google_service_account_iam_member" "deployer_acts_as_run" {
  service_account_id = google_service_account.run.name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${local.deployer}"
}

# --- Secrets (the containers; values are typed in Cloud Shell, never here) ---------------
resource "google_secret_manager_secret" "demo" {
  for_each  = var.secrets
  secret_id = each.key
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_iam_member" "run_reads" {
  for_each  = var.secrets
  secret_id = google_secret_manager_secret.demo[each.key].secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${local.run_sa}"
}

# --- Workload Identity Federation: only main of github_repo may act as the deployer ------
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-oidc"
  display_name                       = "GitHub OIDC"
  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  attribute_condition = "assertion.repository == '${var.github_repo}' && assertion.ref == 'refs/heads/main'"
  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account_iam_member" "github_acts_as_deployer" {
  service_account_id = google_service_account.deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_repo}"
}

# --- Budget (new): emails you; it never stops a service ---------------------------------
resource "google_billing_budget" "pitwall" {
  billing_account = var.billing_account
  display_name    = "Pit Wall monthly"

  budget_filter {
    projects = ["projects/${data.google_project.this.number}"]
  }

  amount {
    specified_amount {
      currency_code = var.budget_currency
      units         = tostring(var.budget_amount)
    }
  }

  threshold_rules {
    threshold_percent = 0.5
  }
  threshold_rules {
    threshold_percent = 0.9
  }
  threshold_rules {
    threshold_percent = 1.0
  }
  threshold_rules {
    threshold_percent = 1.0
    spend_basis       = "FORECASTED_SPEND"
  }

  depends_on = [google_project_service.budgets]
}
