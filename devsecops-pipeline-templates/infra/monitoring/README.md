# infra/monitoring — DevSecOps reporting plane

Terraform, not Bicep — this targets an **existing** Log Analytics workspace
you already own; it never creates the workspace.

## What it creates

- 3 custom tables in your workspace: `DevSecOpsFindings_CL`, `DevSecOpsScans_CL`, `DevSecOpsCompliance_CL`
- 1 Data Collection Endpoint + 1 Data Collection Rule (Logs Ingestion API, the current non-deprecated way to push custom logs)
- Optionally, an RBAC role assignment ("Monitoring Metrics Publisher" on the DCR) for the identity that will publish
- Optionally, the DevSecOps Status Workbook

See `../../docs/reporting.md` for the end-to-end story (why this exists, how it's wired into the pipeline).

## Usage

```hcl
module "devsecops_monitoring" {
  source = "./infra/monitoring"

  log_analytics_workspace_id = "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<name>"
  environment                 = "prod"
  publisher_principal_id      = "<object id of the ADO federated service connection's app registration>"
}
```

Or `cd infra/monitoring && terraform init && terraform plan` directly if you'd rather run it standalone — no backend is pinned here, wire in whatever backend config the rest of your Terraform estate uses (`-backend-config=`).

**Before you `apply`:** this repo has no Terraform execution environment to validate against, so review the plan carefully — in particular the `azapi_resource` table schema blocks (`tables.tf`) and the `azurerm_monitor_data_collection_rule` stream declarations (`dcr.tf`) against current provider docs, since these are the parts most likely to drift between provider versions.

## After apply

1. `terraform output` — copy `data_collection_endpoint_ingest_url` and `data_collection_rule_immutable_id` into `templates/variables/monitoring.yml`.
2. Create an ADO service connection with workload identity federation (no secret) whose app registration is the `publisher_principal_id` you passed above. Name it to match the `azureMonitorServiceConnection` parameter default (`'devsecops-monitor-publisher'`) in `templates/stages/security-scan.yml` — or override that default to match whatever you named it.
3. Flip `enableTelemetry: true` on a pilot repo's pipeline (via `templates/stages/security-scan.yml` parameters) before rolling out further.
4. Open the Workbook: `terraform output workbook_id`, then Azure Portal → Monitor → Workbooks.
