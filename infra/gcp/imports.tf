# Adopt what demo/gcp-setup.sh made. `terraform plan` shows these as "will be imported";
# once applied, the blocks do nothing and can stay. The budget is new, so it is not here.

import {
  for_each = local.apis
  to       = google_project_service.apis[each.key]
  id       = "${var.project_id}/${each.key}"
}

import {
  to = google_artifact_registry_repository.pitwall
  id = "projects/${var.project_id}/locations/${var.region}/repositories/pitwall"
}

import {
  to = google_service_account.run
  id = "projects/${var.project_id}/serviceAccounts/${local.run_sa}"
}

import {
  to = google_service_account.deployer
  id = "projects/${var.project_id}/serviceAccounts/${local.deployer}"
}

import {
  to = google_project_iam_member.deployer_run_admin
  id = "${var.project_id} roles/run.admin serviceAccount:${local.deployer}"
}

import {
  to = google_artifact_registry_repository_iam_member.deployer_writer
  id = "projects/${var.project_id}/locations/${var.region}/repositories/pitwall roles/artifactregistry.writer serviceAccount:${local.deployer}"
}

import {
  to = google_service_account_iam_member.deployer_acts_as_run
  id = "projects/${var.project_id}/serviceAccounts/${local.run_sa} roles/iam.serviceAccountUser serviceAccount:${local.deployer}"
}

import {
  for_each = var.secrets
  to       = google_secret_manager_secret.demo[each.key]
  id       = "projects/${var.project_id}/secrets/${each.key}"
}

import {
  for_each = var.secrets
  to       = google_secret_manager_secret_iam_member.run_reads[each.key]
  id       = "projects/${var.project_id}/secrets/${each.key} roles/secretmanager.secretAccessor serviceAccount:${local.run_sa}"
}

import {
  to = google_iam_workload_identity_pool.github
  id = "projects/${var.project_id}/locations/global/workloadIdentityPools/github"
}

import {
  to = google_iam_workload_identity_pool_provider.github
  id = "projects/${var.project_id}/locations/global/workloadIdentityPools/github/providers/github-oidc"
}

import {
  to = google_service_account_iam_member.github_acts_as_deployer
  id = "projects/${var.project_id}/serviceAccounts/${local.deployer} roles/iam.workloadIdentityUser principalSet://iam.googleapis.com/projects/${data.google_project.this.number}/locations/global/workloadIdentityPools/github/attribute.repository/${var.github_repo}"
}
