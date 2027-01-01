variable "project_id" {
  type    = string
  default = "pitwall-519410"
}

variable "region" {
  type    = string
  default = "europe-west4" # Netherlands
}

variable "github_repo" {
  type        = string
  description = "The repo whose main branch may deploy the demo (Workload Identity Federation)."
  default     = "Dawoodikram482/pitwall-ui"
}

variable "secrets" {
  type        = set(string)
  description = "The Secret Manager secrets gcp-setup.sh made; leave out the two Langfuse ones if you skipped them. Terraform manages the secrets, never their values."
  default     = ["groq-api-key", "pitwall-reader-url", "langfuse-public-key", "langfuse-secret-key"]
}

variable "billing_account" {
  type        = string
  description = "Your billing account ID (Billing > Account management), like 012345-6789AB-CDEF01. Only for the budget."
}

variable "budget_amount" {
  type        = number
  description = "Monthly budget; emails at 50%, 90% and 100% of it. It warns, it does not stop anything."
  default     = 5
}

variable "budget_currency" {
  type        = string
  description = "Must be your billing account's currency."
  default     = "EUR"
}
