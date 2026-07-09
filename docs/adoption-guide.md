# DevSecOps adoption guide (for project teams)

Your repo is being onboarded to the platform DevSecOps pipeline template. Here is what changes, what you need to do, and where to get help.

## What you get automatically

Every PR and every push to `main` now runs:

1. **Secrets scan (Gitleaks)** — blocks merge on any leaked credential.
2. **SAST (SonarQube + Semgrep)** — code quality + OWASP Top-10 security rules.
3. **SCA (Trivy + OWASP Dependency-Check)** — third-party dep vulns + license check.
4. **IaC scan (Checkov + tfsec)** — Terraform / Bicep / ARM / K8s / Dockerfile.
5. **Container scan (Trivy image)** — runs after your image is built and pushed.
6. **SBOM (Syft) + signing (cosign)** — every image gets a CycloneDX SBOM and a cosign signature attached.
7. **DAST (OWASP ZAP)** — baseline scan against your Dev URL, warn-only initially.

Plus a SonarQube quality gate: new code must hit 70% coverage, 0 new bugs/vulns, security hotspots reviewed.

## What you need to do

1. Merge the auto-PR labelled `chore(devsecops): onboard to ...`.
2. After merge, fix any failing builds within 2 weeks (see [tuning playbook](runbook-pilot.md#tuning-playbook-common-findings)).
3. For unavoidable false positives, add suppressions (see [exceptions.md](exceptions.md)). Suppressions need Security team review.

## Customising the pipeline

The template covers 90% of cases via parameters. Edit your `azure-pipelines.yml`:

```yaml
resources:
  repositories:
    - repository: devsecops-templates
      type: git
      name: Platform/devsecops-pipeline-templates
      ref: refs/tags/v1

extends:
  template: templates/pipelines/dotnet.yml@devsecops-templates
  parameters:
    sourcePath: apps/orders-api
    projectName: orders-api
    sonarProjectKey: orders-api
    buildConfiguration: Release
    solution: 'src/Orders.sln'
    dockerImageName: orders-api
    deployEnvironment: dev
    dastTargetUrl: 'https://dev.orders.example.com'
```

You do **not** copy `scripts/` or `templates/` into your repo. The pipeline checks out the platform repo automatically (alias `devsecops-templates`).

Supported overrides (full list in `templates/pipelines/<stack>.yml`):
- `buildCommand`, `testCommand`, `coverageReportPaths`
- `enableSonar`, `enableSemgrep`, `enableDependencyCheck` (booleans)
- `dockerImageName`, `dockerfile`, `deployEnvironment`
- `dastTargetUrl`

You **cannot** disable secrets scanning, SCA, or IaC scanning at the consumer level. That requires a Security-team-approved policy change in the template repo.

## Replacing the placeholder Deploy stage

The template ships with a placeholder Deploy stage. Override it in your `azure-pipelines.yml`:

```yaml
extends:
  template: templates/pipelines/dotnet.yml
  parameters:
    sourcePath: apps/orders-api
    # ...
  stages:
    - stage: Deploy
      dependsOn: [SecurityScan, ContainerBuildScan]
      jobs:
        - deployment: deploy_dev
          environment: dev
          strategy:
            runOnce:
              deploy:
                steps:
                  - task: AzureWebApp@1
                    inputs:
                      azureSubscription: az-dev
                      appName: orders-api-dev
                      imageName: $(ACR_LOGIN_SERVER)/orders-api:$(Build.BuildId)
```

(Note: stage-level overrides need template author guidance — for v1 this means raising an issue, v1.1 will support `${{ steps }}` injection points.)

## Pipeline failed — what now?

| Stage | Likely cause | First action |
|---|---|---|
| `secrets_gitleaks` | Real credential leaked, or test fixture flagged | Rotate the credential immediately if real; otherwise add `.gitleaks.toml` allowlist scoped to tests. |
| `sast_semgrep` | OWASP rule flagged framework idiom | Fix the issue, or open security exception PR. |
| `sast_sonarqube` (quality gate) | Coverage on new code below 70% | Add tests for new lines. |
| `sca_trivy` / `sca_dependency_check` | Vulnerable transitive dep | Upgrade direct dep, or pin transitive. |
| `iac_checkov` | Terraform/Bicep misconfig | Fix the resource; for unavoidable cases, add a Checkov skip-comment with a reason. |
| `container_trivy` | Vulnerable base image | Bump base image tag. |

## Getting help

- Slack: `#platform-devsecops`
- Office hours: Tuesdays 14:00 UTC
- Open an issue on the `devsecops-pipeline-templates` platform repo for template bugs or feature requests
