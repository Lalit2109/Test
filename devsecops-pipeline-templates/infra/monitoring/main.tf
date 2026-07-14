data "azurerm_log_analytics_workspace" "target" {
  name                = local.law_name
  resource_group_name = local.law_resource_group
}

resource "azurerm_monitor_data_collection_endpoint" "devsecops" {
  name                = "dce-devsecops-${var.environment}"
  resource_group_name = local.resource_group_name
  location            = local.location
  # kind is only Windows/Linux in this provider (tied to Azure Monitor Agent on
  # a VM) -- irrelevant here since this DCE is used purely for direct custom-log
  # ingestion via the Logs Ingestion API, no agent/VM involved. Left unset.
  public_network_access_enabled = true
  tags                          = var.tags
}
