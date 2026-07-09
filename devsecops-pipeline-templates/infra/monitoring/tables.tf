# Custom Log Analytics tables. Created directly against the ARM REST API via
# azapi because azurerm_log_analytics_workspace_table does not yet support
# defining a new custom schema (only managing retention on tables that
# already exist) — see https://learn.microsoft.com/azure/azure-monitor/logs/create-custom-table.
#
# NOTE: run `terraform plan` and review against current provider docs before
# apply — the azapi resource type/api-version pins below should be reconfirmed
# against whatever azapi provider version you lock to.

resource "azapi_resource" "findings_table" {
  type      = "Microsoft.OperationalInsights/workspaces/tables@2022-10-01"
  name      = "DevSecOpsFindings_CL"
  parent_id = var.log_analytics_workspace_id

  body = jsonencode({
    properties = {
      totalRetentionInDays = var.table_total_retention_days
      retentionInDays       = var.table_retention_days
      schema = {
        name    = "DevSecOpsFindings_CL"
        columns = local.findings_columns
      }
    }
  })
}

resource "azapi_resource" "scans_table" {
  type      = "Microsoft.OperationalInsights/workspaces/tables@2022-10-01"
  name      = "DevSecOpsScans_CL"
  parent_id = var.log_analytics_workspace_id

  body = jsonencode({
    properties = {
      totalRetentionInDays = var.table_total_retention_days
      retentionInDays       = var.table_retention_days
      schema = {
        name    = "DevSecOpsScans_CL"
        columns = local.scans_columns
      }
    }
  })
}

resource "azapi_resource" "compliance_table" {
  type      = "Microsoft.OperationalInsights/workspaces/tables@2022-10-01"
  name      = "DevSecOpsCompliance_CL"
  parent_id = var.log_analytics_workspace_id

  body = jsonencode({
    properties = {
      # Compliance rows are weekly and low-volume; keep them longer for trend history.
      totalRetentionInDays = max(var.table_total_retention_days, 730)
      retentionInDays       = var.table_retention_days
      schema = {
        name    = "DevSecOpsCompliance_CL"
        columns = local.compliance_columns
      }
    }
  })
}
