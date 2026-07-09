# Single source of truth for the three custom table schemas. Referenced by
# both tables.tf (custom table schema, via jsonencode) and dcr.tf (DCR stream
# declarations, via dynamic "column" blocks) so the two can't drift apart.

locals {
  law_id_parts        = split("/", var.log_analytics_workspace_id)
  law_subscription_id = local.law_id_parts[2]
  law_resource_group  = local.law_id_parts[4]
  law_name            = local.law_id_parts[8]

  resource_group_name = coalesce(var.resource_group_name, local.law_resource_group)
  location             = coalesce(var.location, data.azurerm_log_analytics_workspace.target.location)

  # One row per SARIF finding, emitted by templates/steps/emit-telemetry.yml
  # from the aggregate_reports job at the end of every security-scan run.
  findings_columns = [
    { name = "TimeGenerated", type = "datetime" },
    { name = "Organization", type = "string" },
    { name = "ProjectName", type = "string" },
    { name = "RepoName", type = "string" },
    { name = "Branch", type = "string" },
    { name = "BuildId", type = "string" },
    { name = "BuildUrl", type = "string" },
    { name = "Stack", type = "string" },
    { name = "Tier", type = "string" },
    { name = "Scanner", type = "string" },
    { name = "RuleId", type = "string" },
    { name = "Severity", type = "string" },
    { name = "Title", type = "string" },
    { name = "FilePath", type = "string" },
    { name = "StartLine", type = "int" },
    { name = "Fingerprint", type = "string" },
    { name = "Suppressed", type = "boolean" },
    { name = "Commit", type = "string" },
    { name = "BuildReason", type = "string" },
  ]

  # One row per scanner job execution (fires whether or not it found
  # anything) — this is what lets the workbook answer "did repo X actually
  # run scanner Y" rather than only "what did scanner Y find".
  scans_columns = [
    { name = "TimeGenerated", type = "datetime" },
    { name = "Organization", type = "string" },
    { name = "ProjectName", type = "string" },
    { name = "RepoName", type = "string" },
    { name = "Branch", type = "string" },
    { name = "BuildId", type = "string" },
    { name = "BuildUrl", type = "string" },
    { name = "Stack", type = "string" },
    { name = "Tier", type = "string" },
    { name = "Scanner", type = "string" },
    { name = "Status", type = "string" },
    { name = "FindingsTotal", type = "int" },
    { name = "FindingsCritical", type = "int" },
    { name = "FindingsHigh", type = "int" },
    { name = "FindingsMedium", type = "int" },
    { name = "FindingsLow", type = "int" },
    { name = "DurationSeconds", type = "real" },
    { name = "BuildReason", type = "string" },
  ]

  # One row per repo per compliance-report.ps1 run (weekly).
  compliance_columns = [
    { name = "TimeGenerated", type = "datetime" },
    { name = "ProjectName", type = "string" },
    { name = "RepoName", type = "string" },
    { name = "DefaultBranch", type = "string" },
    { name = "HasPipeline", type = "boolean" },
    { name = "ExtendsTemplate", type = "boolean" },
    { name = "PinnedRef", type = "string" },
    { name = "CompliantRef", type = "boolean" },
    { name = "Stack", type = "string" },
    { name = "HasBuildPolicy", type = "boolean" },
    { name = "LastBuildResult", type = "string" },
    { name = "LastBuildFinished", type = "datetime" },
    { name = "SuppressionsCount", type = "int" },
    { name = "Status", type = "string" },
  ]
}
