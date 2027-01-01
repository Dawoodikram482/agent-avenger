# infra/gcp: the public demo's Google Cloud setup, as code (PW-28)

`demo/gcp-setup.sh` in pitwall-ui made the demo's project by hand (PW-29). This config
describes the same things, adopts them with `import` blocks (no `terraform import`
commands to type) and adds a monthly **budget** that emails you at 50%, 90% and 100%.

Managed here: the APIs, Artifact Registry `pitwall` with its clean-up rules, the two service
accounts and their roles, the four secrets (not their values), Workload Identity Federation
for pitwall-ui's main branch, and the budget. Not here: the Cloud Run service (the demo
workflow deploys it) and secret values (typed in Cloud Shell, never in Terraform state).

Run it in **Cloud Shell** (it has Terraform and signs you in):

```bash
git clone https://github.com/Dawoodikram482/agent-avenger && cd agent-avenger/infra/gcp
# once: the bucket that keeps Terraform's state, with old versions kept
gcloud storage buckets create gs://pitwall-519410-tfstate --location=europe-west4 \
  --uniform-bucket-level-access --public-access-prevention
gcloud storage buckets update gs://pitwall-519410-tfstate --versioning

terraform init
terraform plan -var billing_account=XXXXXX-XXXXXX-XXXXXX
```

The plan must say **"23 to import, 2 to add, 0 to change, 0 to destroy"** (the two added
are the budget and its API; 19 to import if you skipped Langfuse). A small "change" on the
Artifact Registry clean-up rules is fine (the same rules, written differently); anything
else to change or destroy: stop and check what differs. Then:

```bash
terraform apply -var billing_account=XXXXXX-XXXXXX-XXXXXX
```

If you skipped Langfuse in gcp-setup.sh, add
`-var 'secrets=["groq-api-key","pitwall-reader-url"]'` to both commands. If you already
made a budget in the console, delete that one first, or you get two emails each time.
