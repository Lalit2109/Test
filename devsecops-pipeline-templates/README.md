# devsecops-pipeline-templates

Centralized Azure DevOps pipeline templates that bake SAST, SCA, secrets, IaC, container, SBOM and DAST scanning into every project pipeline across 350+ Azure Repos.

## Quickstart for a consumer repo

Drop this `azure-pipelines.yml` at the root of your repo:

```yaml
resources:
  repositories:
    - repository: templates
      type: git
      name: Platform/devsecops-pipeline-templates
      ref: refs/tags/v1

extends:
  template: templates/pipelines/dotnet.yml@templates
  parameters:
    projectName: orders-api
    sonarProjectKey: orders-api
    buildConfiguration: Release
    dockerImageName: orders-api
    deployEnvironment: dev
```

Replace `dotnet.yml` with `node.yml`, `java.yml`, `react.yml`, `terraform.yml`, or `generic.yml` as appropriate.

## What runs in every pipeline

| Layer | Tool | Default gate |
|---|---|---|
| Secrets | Gitleaks | Any finding fails |
| SAST | SonarQube + Semgrep | Quality gate + HIGH/CRITICAL |
| SCA | Trivy fs + OWASP DC | HIGH/CRITICAL with fix |
| IaC | Checkov + tfsec | HIGH/CRITICAL |
| Container | Trivy image | HIGH/CRITICAL with fix |
| SBOM | Syft + cosign | Generate + sign |
| DAST | OWASP ZAP baseline | Warn only |

## Layout

```
templates/pipelines/   stack entry points (consumers extend these)
templates/stages/      reusable stages (security-scan, build, test, deploy)
templates/jobs/        atomic scanner jobs (one per tool)
templates/steps/       reusable step blocks (install, publish SARIF)
templates/variables/   shared var groups
scripts/               bulk-onboard, severity-gate, compliance-report
policies/              SonarQube quality gate, branch policy JSON, Checkov rules
infra/sonarqube/       Bicep IaC to provision SonarQube
docs/                  adoption, exceptions, tuning, runbooks
```

## Versioning

Semver tags (`v1`, `v1.1`, `v2`). Consumers MUST pin to a tag (`refs/tags/v1`), never `refs/heads/main`. Enforced by the PR check in `.github/workflows/check-consumer-pins.yml` and the ADO equivalent in `templates/pipelines/_self-check.yml`.

## Exceptions

Each consumer repo may carry a `.security/suppressions.yml` to suppress specific findings. PRs touching that file require approval from the `Security` group. See [docs/exceptions.md](docs/exceptions.md).
