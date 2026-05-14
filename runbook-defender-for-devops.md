# Runbook: Microsoft Defender for DevOps + Defender CSPM

Defender for DevOps centralizes SARIF results from every pipeline into one dashboard inside Defender for Cloud. It is the lowest-cost way to get a single pane of glass across 350 repos.

## What you get

- All SARIF results from ADO pipelines (Gitleaks, Semgrep, Trivy, Checkov, ZAP) in one view
- IaC + secrets findings on PRs surface as Defender for Cloud recommendations
- Repository inventory across the whole org
- DevOps governance posture (branch protection, code owners, etc.)

## One-time enablement

```bash
# 1. Register the Defender for DevOps resource provider
az provider register --namespace Microsoft.Security
az provider register --namespace Microsoft.SecurityDevOps

# 2. Enable Defender CSPM on the subscription (covers DevOps too)
az security pricing create -n CloudPosture --tier Standard

# 3. Create the Azure DevOps connector via portal:
#    Defender for Cloud > Environment settings > + Add environment > Azure DevOps
#    Sign in as an ADO org admin, authorize the GitHub-style OAuth.
#    Select organizations + projects to onboard. Pick "Auto-discover" for new repos.

# 4. Verify (CLI listing is currently limited; use portal):
az security devops list --output table 2>/dev/null || \
  echo "Use Defender for Cloud > DevOps security to confirm enrollment."
```

## Wiring pipelines to publish SARIF to Defender for DevOps

The Azure DevOps extension `Microsoft Security DevOps` task ingests SARIF and forwards to Defender for Cloud. Add this final job to every consumer pipeline (already included in `templates/stages/security-scan.yml` via `aggregate_reports`):

```yaml
- task: MicrosoftSecurityDevOps@1
  displayName: 'Forward SARIF to Defender for DevOps'
  inputs:
    categories: 'IaC,containers,secrets,code'
    languages: 'all'
    artifactName: 'CodeAnalysisLogs'
    publish: true
```

This task auto-discovers SARIF in the working directory and uploads to the Defender connector. Install the extension once at org level: `Marketplace > Microsoft Security DevOps`.

## Cost note

Defender for DevOps connector is currently free; Defender CSPM is roughly $5/billable resource/month. For 350 repos this is materially cheaper than building your own DefectDojo stack.

## OSS alternative (DefectDojo)

If Defender CSPM cost is unacceptable, deploy DefectDojo on AKS and configure each pipeline to POST SARIF to its `/api/v2/import-scan/` endpoint. Trade-off: you operate the dashboard.
