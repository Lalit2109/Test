resource "azurerm_monitor_data_collection_rule" "devsecops" {
  name                        = "dcr-devsecops-${var.environment}"
  resource_group_name         = local.resource_group_name
  location                    = local.location
  data_collection_endpoint_id = azurerm_monitor_data_collection_endpoint.devsecops.id
  tags                         = var.tags

  destinations {
    log_analytics {
      workspace_resource_id = var.log_analytics_workspace_id
      name                   = "devsecopsLaw"
    }
  }

  data_flow {
    streams       = ["Custom-DevSecOpsFindings_CL"]
    destinations  = ["devsecopsLaw"]
    output_stream = "Custom-DevSecOpsFindings_CL"
    transform_kql = "source"
  }

  data_flow {
    streams       = ["Custom-DevSecOpsScans_CL"]
    destinations  = ["devsecopsLaw"]
    output_stream = "Custom-DevSecOpsScans_CL"
    transform_kql = "source"
  }

  data_flow {
    streams       = ["Custom-DevSecOpsCompliance_CL"]
    destinations  = ["devsecopsLaw"]
    output_stream = "Custom-DevSecOpsCompliance_CL"
    transform_kql = "source"
  }

  stream_declaration {
    stream_name = "Custom-DevSecOpsFindings_CL"

    dynamic "column" {
      for_each = local.findings_columns
      content {
        name = column.value.name
        type = column.value.type
      }
    }
  }

  stream_declaration {
    stream_name = "Custom-DevSecOpsScans_CL"

    dynamic "column" {
      for_each = local.scans_columns
      content {
        name = column.value.name
        type = column.value.type
      }
    }
  }

  stream_declaration {
    stream_name = "Custom-DevSecOpsCompliance_CL"

    dynamic "column" {
      for_each = local.compliance_columns
      content {
        name = column.value.name
        type = column.value.type
      }
    }
  }

  depends_on = [
    azapi_resource.findings_table,
    azapi_resource.scans_table,
    azapi_resource.compliance_table,
  ]
}

# Lets the publishing identity (e.g. the ADO service connection's federated
# app registration) POST logs to this DCR without a shared key/secret.
resource "azurerm_role_assignment" "publisher" {
  count                = var.publisher_principal_id == null ? 0 : 1
  scope                = azurerm_monitor_data_collection_rule.devsecops.id
  role_definition_name = "Monitoring Metrics Publisher"
  principal_id          = var.publisher_principal_id
}
