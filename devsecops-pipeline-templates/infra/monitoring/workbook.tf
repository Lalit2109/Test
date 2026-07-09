# Workbook resource `name` must be a GUID (ARM requirement for
# Microsoft.Insights/workbooks) — derived deterministically so re-applies
# don't churn identity. Human-readable name is `display_name`.

resource "azurerm_application_insights_workbook" "devsecops" {
  count = var.deploy_workbook ? 1 : 0

  name                 = uuidv5("dns", "devsecops-status-workbook-${var.environment}")
  resource_group_name  = local.resource_group_name
  location             = local.location
  display_name         = "DevSecOps Status (${var.environment})"
  source_id            = var.log_analytics_workspace_id
  category             = "workbook"
  tags                 = var.tags

  data_json = templatefile("${path.module}/workbook.json.tftpl", {
    workspace_id = var.log_analytics_workspace_id
  })

  depends_on = [
    azapi_resource.findings_table,
    azapi_resource.scans_table,
    azapi_resource.compliance_table,
  ]
}
