output "data_collection_endpoint_ingest_url" {
  description = "Set as AZURE_MONITOR_DCE_ENDPOINT in templates/variables/monitoring.yml (or a variable group)."
  value       = azurerm_monitor_data_collection_endpoint.devsecops.logs_ingestion_endpoint
}

output "data_collection_rule_immutable_id" {
  description = "Set as AZURE_MONITOR_DCR_IMMUTABLE_ID in templates/variables/monitoring.yml (or a variable group)."
  value       = azurerm_monitor_data_collection_rule.devsecops.immutable_id
}

output "stream_names" {
  value = {
    findings   = "Custom-DevSecOpsFindings_CL"
    scans      = "Custom-DevSecOpsScans_CL"
    compliance = "Custom-DevSecOpsCompliance_CL"
  }
}

output "table_names" {
  value = {
    findings   = azapi_resource.findings_table.name
    scans      = azapi_resource.scans_table.name
    compliance = azapi_resource.compliance_table.name
  }
}

output "workbook_id" {
  value       = var.deploy_workbook ? azurerm_application_insights_workbook.devsecops[0].id : null
  description = "Open in the portal: Azure Monitor > Workbooks > (this resource)."
}
