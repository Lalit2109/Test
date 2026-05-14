# Runbook: Pilot onboarding (Phase 1)

Goal: prove the template on one repo per stack, capture suppressions, tune thresholds, lock the v1 contract before bulk rollout.

## Pick the pilot set (6–8 repos)

| # | Stack       | Suggested type                   | Why this profile matters |
|---|-------------|----------------------------------|---|
| 1 | .NET        | Long-lived API with NuGet deps   | Validates SonarQube .NET scanner, dotnet test coverage path |
| 2 | Node        | Service with npm + Dockerfile    | Validates SCA + container scan + cosign signing |
| 3 | Java        | Maven service with Jacoco        | Validates Sonar Java + Maven coverage path |
| 4 | React       | SPA with build + Dockerfile      | Validates Node template inheritance, asset build |
| 5 | Terraform   | Module-heavy infra repo          | Validates Checkov + tfsec, terraform plan stage |
| 6 | Mixed/monorepo | Repo with multiple Dockerfiles | Stress-tests parallelism and per-folder Sonar keys |
| 7 (optional) | Legacy .NET Framework | One older repo        | Catches old-toolchain edge cases early |
| 8 (optional) | High-traffic API for DAST | One repo with stable dev URL | Validates ZAP integration |

Avoid picking only greenfield repos — pilots must hit real-world false positive rates.

## Per-pilot procedure

1. Branch the consumer repo: `devsecops/pilot-onboarding`.
2. Add `azure-pipelines.yml` from `docs/examples/<stack>.yml`.
3. Add empty `.security/suppressions.yml` (placeholder, no entries yet).
4. Open PR, run the pipeline once. Expected: 0 false fails on the security stage if the repo is healthy; if it fails on a stack-specific quirk, that is a template bug to fix.
5. Triage findings:
   - True positive HIGH/CRITICAL: open a fix PR. Do not suppress.
   - False positive: add to `suppressions.yml` with `reason` + `expires` (max 90 days for v1).
   - Tool noise across multiple repos: open issue on the template repo, tune the rule pack, ship a template patch.
6. Merge the consumer PR once pipeline is green.
7. Apply branch policy (build validation + status check `security/sonarqube`).
8. Run nightly for 5 days. If no flaky fails, declare pilot complete.

## Decisions to lock before Phase 2

- [ ] Final severity threshold (`SEVERITY_FAIL_LEVEL`) — default HIGH, only relax if FP rate > 10%.
- [ ] Per-stack tool exclusions (e.g. disable Dependency-Check for React if Trivy covers npm well enough).
- [ ] Suppression file schema accepted by all pilot teams.
- [ ] Quality gate coverage threshold (default 70% on new code) — confirm pilots meet it.
- [ ] SLA for green pipeline turnaround (target: median 8 min for full security stage).
- [ ] Defender for DevOps dashboard owner (security team has access).

## Tuning playbook (common findings)

| Finding pattern                              | Action |
|---|---|
| Gitleaks: test fixtures with fake JWTs       | Add `.gitleaks.toml` allowlist in consumer repo, scoped to `**/tests/**`. |
| Trivy: HIGH in transitive dep, no fix yet    | `fail_on_fixed_only=true` (default) already ignores. |
| Checkov: rule fails on dev-only resource     | Move dev resources to `infra/dev/` and exclude via `--skip-path`. |
| Semgrep: framework idiom flagged             | Override rule in consumer `.semgrep.yml`, never disable globally without security sign-off. |
| SonarQube: legacy code violates coverage gate | Use *new code* metric — gate only blocks regressions, not existing legacy. |

## Exit criteria

Promote v1 to GA (= bulk rollout starts) when:

- All 6+ pilots have 5 consecutive green nightly runs.
- Suppression list across pilots totals < 30 entries.
- Median full pipeline duration < 12 min.
- Sec team signs off on quality gate.
