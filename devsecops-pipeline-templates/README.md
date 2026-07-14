# devsecops-pipeline-templates

Central Azure DevOps pipeline platform: SAST, SCA, secrets, IaC and DAST. **Application repos stay thin** — they only declare a template resource and `extends`; `scripts/` and `policies/` live here.

## Platform repo layout

```text
devsecops-pipeline-templates/     # this repo (ADO: Platform/devsecops-pipeline-templates)
  templates/pipelines/            stack entry points
  templates/stages/               security-scan, dast
  templates/jobs/                 per-scanner jobs
  templates/steps/                checkout (self + platform), install, severity-gate
  scripts/                        summarize-sarif.py, severity-gate.sh, bulk-onboard, …
  policies/                       Checkov custom rules, Sonar gate config
  docs/examples/                  thin consumer azure-pipelines.yml samples
```

## Consumer repo (350+ app repos)

Each consumer needs only:

```text
my-terraform-repo/
  azure-pipelines.yml       # ~20 lines — see docs/consumer-pipeline.md
  infra/                    # or apps/… — scanned via sourcePath
  .security/suppressions.yml
```

Example `azure-pipelines.yml`:

```yaml
resources:
  repositories:
    - repository: devsecops-templates
      type: git
      name: Platform/devsecops-pipeline-templates
      ref: refs/tags/v1

extends:
  template: templates/pipelines/terraform.yml@devsecops-templates
  parameters:
    sourcePath: .
    projectName: platform-network
```

Jobs check out **your repo** (`self`) and **this platform repo** (`devsecops-templates` → `_platform/`) so `summarize-sarif.py` and `severity-gate.sh` are not copied per consumer.

Full details: [docs/consumer-pipeline.md](docs/consumer-pipeline.md).

**Business / stakeholder overview:** [docs/pipeline-flow-business-guide.md](docs/pipeline-flow-business-guide.md) · **[Word (.docx)](docs/pipeline-flow-business-guide.docx)** — flow diagrams, fast vs full scans, Terraform vs app paths, gates, and FAQ.

## Fast vs full scans (`runFullSecurityScan`)

| Event | `runFullSecurityScan` | Scans |
|--------|------------------------|--------|
| Push to `feature/*` | `False` | Fast: Gitleaks, Semgrep (secrets/CI + OWASP/CWE ruleset), Checkov (Dockerfile) |
| PR to `main` / `develop` | `True` | Fast + full: SonarQube, Trivy, full Checkov (terraform stack only) — Semgrep does not run here, SonarQube is the SAST authority; OWASP Dependency-Check is opt-in (`enableDependencyCheck: true`) |
| Push to `main` / `develop` / `release/*` | `True` | Same as PR |

## Managed DevOps Pool

Set once in each stack pipeline default `agentPool` block:

```yaml
agentPool:
  name: 'your-managed-pool-name'
  linuxImage: 'ubuntu-22.04'
  windowsImage: 'windows-2025'
```

## Self-CI (this repo)

Pipeline YAML path: `templates/pipelines/_self-ci.yml` — validates templates and examples; uses local `scripts/` (no second repository checkout).

## Bulk onboard

```powershell
$env:AZURE_DEVOPS_EXT_PAT = '<pat>'
./scripts/bulk-onboard.ps1 -OrgUrl https://dev.azure.com/contoso -ReposCsv repos.csv `
  -TemplateProject Platform -TemplateRepoName devsecops-pipeline-templates -TemplateVersion v1
```

Commits thin `azure-pipelines.yml` with `resources` + `extends@devsecops-templates`.

## Exceptions

`.security/suppressions.yml` under each app folder (`sourcePath`). See [exceptions.md](../docs/exceptions.md).

Gitleaks findings (secrets) aren't covered by `suppressions.yml` — see
[docs/gitleaks-secret-remediation.md](docs/gitleaks-secret-remediation.md) for
rotating a credential and suppressing a finding found in old commit history.

## Reporting

Cross-repo status (findings trend, scanner coverage, fleet compliance) via Log Analytics + an Azure Workbook — no paid add-ons. Opt in per pipeline with `enableTelemetry: true`. See [docs/reporting.md](docs/reporting.md) and [infra/monitoring/](infra/monitoring/).
