# Thin consumer pipeline

Application repos do **not** copy `scripts/` or `templates/`. They reference this platform repo once.

## Required `azure-pipelines.yml`

```yaml
resources:
  repositories:
    - repository: devsecops-templates
      type: git
      name: Platform/devsecops-pipeline-templates   # <project>/<repo>
      ref: refs/tags/v1                             # pin platform version

extends:
  template: templates/pipelines/terraform.yml@devsecops-templates
  parameters:
    sourcePath: .
    projectName: my-service
```

Rules:

- Resource alias **must** be `devsecops-templates` (used by `checkout-sources.yml`).
- `name` is your Azure DevOps project and repo path for this platform repository.
- Pin `ref` to a tag; bump when the platform team releases a new version.

## Already have a build/package/deploy pipeline?

Don't switch to the whole-pipeline form above — it would fight with your existing Build/Deploy stages. Instead, keep your own `azure-pipelines.yml` (your own `trigger`/`pr`, your own Build and Deploy stages) and insert just the `SecurityScan` **stage**:

```yaml
stages:
  - stage: Build
    jobs: [ ... ]          # your existing build/package, untouched

  - template: templates/stages/security-scan.yml@devsecops-templates
    parameters:
      agentPool: { name: managed-devops-pool, linuxImage: ubuntu-22.04, windowsImage: windows-2025 }
      sourcePath: .
      stack: node
      projectName: my-service
      dependsOn: [Build]

  - stage: Deploy
    dependsOn: [Build, SecurityScan]   # gate your existing deploy on scan results
    jobs: [ ... ]          # your existing deploy, untouched
```

The `resources.repositories` block, `.security/suppressions.yml`, and branch-policy setup are all the same as the whole-pipeline form. Full worked example: [docs/examples/node-existing-pipeline.azure-pipelines.yml](examples/node-existing-pipeline.azure-pipelines.yml).

If your own Build/Deploy stages are themselves `template:` references to an internal template repo (not inline `jobs:`), that's fine too — `resources.repositories` just gets a second entry alongside `devsecops-templates`, and our stage slots in the same way between your two stage templates. Worked example: [docs/examples/node-existing-pipeline-nested-templates.azure-pipelines.yml](examples/node-existing-pipeline-nested-templates.azure-pipelines.yml). One gotcha: a templated stage's name comes from whatever that template calls it internally, not something you can rename from the call site — check with whoever owns your internal template for the actual stage name before wiring `dependsOn`.

## First run

Authorize the `devsecops-templates` repository when Azure DevOps prompts (YAML pipeline resource authorization).

## What stays in the consumer repo

- Application or Terraform code
- `azure-pipelines.yml` (snippet above)
- `.security/suppressions.yml` (under `sourcePath` if not repo root)

## Platform scripts path on the agent

Platform checkout uses `path: _platform` under **`$(Pipeline.Workspace)`** (not under `Build.SourcesDirectory` `/s/`).  
Scripts: `$(Pipeline.Workspace)/_platform/scripts/`.

## Platform repo self-CI

`templates/pipelines/_self-ci.yml` runs inside this repo and uses `checkout: self` only (no second repository).

## Sonar project key and service connection

`sonarProjectKey` is **optional**. If omitted, `templates/jobs/sast-sonarqube.yml` derives one at runtime from `<ADO project>-<repo name>`, sanitized to Sonar's allowed charset. Pass it explicitly only if you need a specific existing SonarQube project key (e.g. migrating an existing project).

`sonarServiceConnection` is also **optional** and defaults to the platform-wide `$(SONAR_SERVICE_CONNECTION)` (from `templates/variables/sonarqube.yml`). Pass it explicitly if this project needs to publish to a *different* SonarQube service connection than the platform default — e.g. a separate SonarQube instance for a specific team or business unit:

```yaml
extends:
  template: templates/pipelines/node.yml@devsecops-templates
  parameters:
    sourcePath: .
    projectName: my-service
    sonarServiceConnection: sonarqube-teamx   # must already exist as an ADO service connection
```

## One-time platform prerequisites

These must exist in Azure DevOps (org/project level) before *any* consumer pipeline extending these templates will succeed — set up once by the platform team, not per-repo:

| Name | Kind | Used by | Required? |
|---|---|---|---|
| `sonarqube-prod` (`SONAR_SERVICE_CONNECTION`) | Service connection (SonarQube) | `sast-sonarqube.yml` | Only if `enableSonar: true` (default for dotnet/java/node/react; default **false** for generic — see its param comment) |
| `devsecops-nvd` | Variable group, secret `NVD_API_KEY` ([free key](https://nvd.nist.gov/developers/request-an-api-key)) | `sca-dependency-check.yml` | Only if `enableDependencyCheck: true`. **Without this, expect 20-40+ min scans** — NVD rate-limits unauthenticated API calls hard. |
| `devsecops-monitor-publisher` (`AZURE_MONITOR_SERVICE_CONNECTION`) | Service connection (Azure RM, workload-identity-federated) | `emit-telemetry.yml` | Only if `enableTelemetry: true` (default off) — see [reporting.md](reporting.md) |
| Managed DevOps Pool (`managed-devops-pool` or your name) | Agent pool | every job | Always |

Actual values live in `templates/variables/sonarqube.yml` — the names above are the shipped defaults; the platform team edits that file to point at a real service connection, consumers never see it.

**Container build/scan/SBOM/sign support has been removed** (this org doesn't build or ship containers) — `acr-platform` (`ACR_SERVICE_CONNECTION`) and `kv-platform-signing` (`COSIGN_KEY_VAULT`) are not needed. The removed templates (`templates/variables/acr.yml`, `templates/stages/container-and-sbom.yml`, `templates/jobs/container-trivy.yml`, `templates/jobs/sbom-syft-cosign.yml`, plus the `dockerImageName`/`dockerfile` parameters on every pipeline template) are preserved as-is on the `feature/container-scanning-reserved` branch if this ever needs to come back.
