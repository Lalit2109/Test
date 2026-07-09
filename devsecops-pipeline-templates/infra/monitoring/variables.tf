variable "log_analytics_workspace_id" {
  description = "Resource ID of the EXISTING Log Analytics workspace that will receive DevSecOps telemetry, e.g. /subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.OperationalInsights/workspaces/<name>. This module creates new custom tables in it — it never creates the workspace itself."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the new Data Collection Endpoint / Rule / Workbook. Defaults to the target workspace's own resource group."
  type        = string
  default     = null
}

variable "location" {
  description = "Azure region for the new DCE/DCR/Workbook. Defaults to the target workspace's own region."
  type        = string
  default     = null
}

variable "environment" {
  description = "Short suffix used in resource names, e.g. 'prod' or 'nonprod'."
  type        = string
  default     = "prod"
}

variable "table_retention_days" {
  description = "Interactive retention (days) for the custom DevSecOps tables."
  type        = number
  default     = 90
}

variable "table_total_retention_days" {
  description = "Total retention including long-term/archive (days) for the custom DevSecOps tables."
  type        = number
  default     = 365
}

variable "publisher_principal_id" {
  description = "Object ID of the identity that will publish telemetry (e.g. the Entra app registration behind an ADO workload-identity-federated service connection). Granted 'Monitoring Metrics Publisher' on the DCR. Leave null to assign this role outside Terraform."
  type        = string
  default     = null
}

variable "deploy_workbook" {
  description = "Whether to deploy the DevSecOps status Workbook against this workspace."
  type        = bool
  default     = true
}

variable "tags" {
  type    = map(string)
  default = {}
}
