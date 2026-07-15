# DevSecOps reporting — Log Analytics + Workbook

## Why this exists

The platform's own pitch ([devsecops-overview.md](../../docs/devsecops-overview.md)) says the stack is "all open-source / Azure-native, no new paid licenses required" — but the only cross-repo dashboard wired up today is `MicrosoftSecurityDevOps@1` forwarding SARIF to **Microsoft Defender for DevOps** (see `templates/stages/security-scan.yml`, `aggregate_reports` job), which is a paid Defender for Cloud plan. That's the one piece of the design that doesn't match the stated stack.

This adds a reporting plane that's genuinely open/Azure-native at the glue layer: the scanners stay exactly as they are (Gitleaks, Semgrep, Trivy, Checkov, tfsec, OWASP DC, ZAP — all open source), and their SARIF output is pushed into **Log Analytics** custom tables via the **Logs Ingestion API**, visualized with an **Azure Workbook**. The `MicrosoftSecurityDevOps@1` step is left in place (still useful, and free at the Defender for Cloud "foundational" tier) — this is additive, not a replacement.

## Architecture

```mermaid
flowchart LR
    Jobs[Scanner jobs<br/>SARIF] --> Agg[aggregate_reports job]
    Agg -->|enableTelemetry=true| Emit[emit-telemetry.py]
    Emit -->|Logs Ingestion API| DCR[Data Collection Rule]
    DCR --> Findings[DevSecOpsFindings_CL]
    DCR --> Scans[DevSecOpsScans_CL]
    Compliance[compliance-report.ps1<br/>weekly] -->|Logs Ingestion API| DCR
    DCR --> ComplianceTbl[DevSecOpsCompliance_CL]
    Findings & Scans & ComplianceTbl --> Workbook[DevSecOps Status Workbook]
```

Auth is workload-identity-federated (OIDC) end to end — no stored secrets. The ADO service connection's app registration is granted **Monitoring Metrics Publisher** on the Data Collection Rule; each pipeline run mints a short-lived AAD token via `az account get-access-token --resource https://monitor.azure.com`.

## Setup

1. `infra/monitoring/` (Terraform, not Bicep — see [infra/monitoring/README.md](../infra/monitoring/README.md)) creates the 3 custom tables + DCE + DCR in a Log Analytics workspace **you already own** — it never creates the workspace itself.
2. Copy the `terraform output` values `data_collection_endpoint_ingest_url` / `data_collection_rule_immutable_id` into `templates/variables/monitoring.yml`.
3. Create the workload-identity-federated ADO service connection matching the `azureMonitorServiceConnection` parameter default (`'devsecops-monitor-publisher'`) in `templates/stages/security-scan.yml`, whose app registration is the `publisher_principal_id` passed to Terraform.
4. Set `enableTelemetry: true` when calling `templates/stages/security-scan.yml` — off by default, so this doesn't touch any of the 350 existing repos until you opt a pipeline in. Pilot on one or two repos first.
5. Optionally run `scripts/compliance-report.ps1` with `-DceEndpoint` / `-DcrImmutableId` (in addition to its existing CSV/Teams output) so the Workbook's compliance tab has trend data, not just the latest CSV.

## Table schemas

| Table | Grain | Written by |
|---|---|---|
| `DevSecOpsFindings_CL` | one row per SARIF finding, per build | `scripts/emit-telemetry.py` |
| `DevSecOpsScans_CL` | one row per scanner job that produced a SARIF file, per build | `scripts/emit-telemetry.py` |
| `DevSecOpsCompliance_CL` | one row per repo, per `compliance-report.ps1` run (weekly) | `scripts/compliance-report.ps1` |

Column lists live in one place — `infra/monitoring/locals.tf` — shared between the table schema definitions (`tables.tf`) and the DCR stream declarations (`dcr.tf`), so they can't drift apart. `emit-telemetry.py`'s `--*` CLI args and `compliance-report.ps1`'s row mapping must match those columns; if you add a column, update all three.

## What the Workbook shows

Imported from `infra/monitoring/workbook.json.tftpl`. Leads with an **impact scorecard** (repos onboarded, fleet compliant %, distinct secrets/findings caught all-time, onboarding growth trend, findings-caught-over-time by scanner) — this is the section to screenshot for stakeholder updates; it's deliberately all-time cumulative and deduplicated by `Fingerprint`, not filtered by the time-range picker used everywhere else. Below that: findings trend by severity, currently-open findings per repo (reconciled against each repo's latest build, not a raw append-only count), oldest open findings by age, scanner coverage matrix (last 7 days — blank cell means that scanner didn't publish a SARIF for that repo, which is either an intentional `enableXxx: false` or a silently failing job), suppression usage by repo/scanner, and fleet compliance status. It's a flat single page on first import — group items into click-tabs from the Workbook UI if you want that; not pre-built in the JSON to keep first-import risk low.

## Known limitations (v1)

- **`DurationSeconds` in `DevSecOpsScans_CL` is always 0.** Real per-job duration needs the ADO Build Timeline API, not just what's visible from the `aggregate_reports` job. Left as a placeholder rather than faked.
- **Coverage means "produced a SARIF", not "job existed in the pipeline".** A scanner job that fails before writing output (e.g. tool install failure) is invisible to the coverage matrix — same blind spot as a `enableXxx: false` toggle. Cross-check against pipeline run history if a repo looks suspiciously scanner-light.
- **Suppression expiry isn't tracked in Log Analytics yet.** `Suppressed` is a boolean; the `reason`/`owner`/`expires` metadata from `.security/suppressions.yml` (see [exceptions.md](../../docs/exceptions.md)) isn't emitted. Gate-time enforcement of expiry already happens in `severity-gate.sh` independent of this — this is a reporting-visibility gap, not an enforcement gap.
- **Severity classification is now implemented three times** — `scripts/summarize-sarif.py`, the inline Python in `scripts/severity-gate.sh`, and `scripts/emit-telemetry.py`. Each runs in a different context (heredoc vs. standalone script) so they weren't trivially shareable without a larger refactor; noted here rather than hidden. Worth consolidating into one importable module if a fourth consumer shows up.

## Cost

Log Analytics ingestion is pay-per-GB (Analytics-tier retention). Findings/scan rows are small (a few hundred bytes each); at 350 repos with the two-tier scan model from [scan-execution-model.md](../../docs/scan-execution-model.md), expect low-single-digit GB/month — cheap relative to the Managed DevOps Pool compute cost already being spent on the scans themselves. Set `table_retention_days` / `table_total_retention_days` in `infra/monitoring/variables.tf` to control archive cost.
