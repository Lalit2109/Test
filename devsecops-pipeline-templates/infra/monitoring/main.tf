data "azurerm_log_analytics_workspace" "target" {
  name                = local.law_name
  resource_group_name = local.law_resource_group
}

resource "azurerm_monitor_data_collection_endpoint" "devsecops" {
  name                          = "dce-devsecops-${var.environment}"
  resource_group_name           = local.resource_group_name
  location                      = local.location
  kind                          = "Direct"
  public_network_access_enabled = true
  tags                          = var.tags
}
