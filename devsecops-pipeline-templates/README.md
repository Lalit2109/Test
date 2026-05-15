# devsecops-pipeline-templates

Monorepo Azure DevOps pipeline templates: SAST, SCA, secrets, IaC, container, SBOM and DAST — one repo, local `extends`, no external template repository.

## Monorepo layout

Push this folder as the **ADO repo root** (or place under a single org repo):

```text
repo-root/
  templates/pipelines/    stack entry points
  templates/stages/       security-scan, container, dast
  templates/jobs/         per-scanner jobs
  templates/steps/        checkout, install, severity-gate
  scripts/                severity-gate.sh, bulk-onboard, …
  policies/               SonarQube gate, Checkov custom rules
  apps/                   optional: one folder per service
    orders-api/
      azure-pipelines.yml
      .security/suppressions.yml
```

## Quickstart (app in `apps/my-service/`)

```yaml
# apps/orders-api/azure-pipelines.yml
extends:
  template: templates/pipelines/dotnet.yml
  parameters:
    sourcePath: apps/orders-api
    projectName: orders-api
    sonarProjectKey: orders-api
    buildConfiguration: Release
    dockerImageName: orders-api
    deployEnvironment: dev
```

**ADO:** New pipeline → select repo → YAML path = `apps/orders-api/azure-pipelines.yml`.

If the app lives at repo root, set `sourcePath: .` and put `azure-pipelines.yml` at the root.

## Fast vs full scans (`runFullSecurityScan`)

| Event | `runFullSecurityScan` | Scans |
|--------|------------------------|--------|
| Push to `feature/*` | `False` | Fast: Gitleaks, Semgrep (secrets/CI), Checkov (secrets/Dockerfile) |
| PR to `main` / `develop` | `True` | Fast + full: SonarQube, Trivy, OWASP DC, full Semgrep/Checkov, container, … |
| Push to `main` / `develop` / `release/*` | `True` | Same as PR |

See [docs/scan-execution-model.md](docs/scan-execution-model.md) (or repo-root copy if mirrored).

## Managed DevOps Pool

Set once in each stack pipeline default `agentPool` block:

```yaml
agentPool:
  name: 'your-managed-pool-name'
  linuxImage: 'ubuntu-22.04'
  windowsImage: 'windows-2025'
```

## Self-CI

Pipeline YAML path: `templates/pipelines/_self-ci.yml`

## Exceptions

`.security/suppressions.yml` under each app folder (`sourcePath`). See [docs/exceptions.md](docs/exceptions.md).
