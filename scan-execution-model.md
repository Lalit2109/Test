# Scan execution model — when does what run

This is the canonical reference for "which scanners fire at which event". Built around three tiers that progressively trade developer feedback latency for CI cost.

## The three tiers

```mermaid
flowchart LR
    Commit[git commit<br/>local] --> T0{Tier 0<br/>Pre-commit hook}
    T0 --> Push[git push<br/>feature branch]
    Push --> T1[Tier 1<br/>Fast CI ~90s]
    T1 --> PR[Open PR<br/>or push to PR]
    PR --> T2[Tier 2<br/>Full CI ~8 min]
    T2 --> Merge[Merge to main/develop]
    Merge --> T2b[Tier 2 again<br/>+ Deploy + DAST]
```

| Tier  | Where it runs           | When               | Latency        | CI cost     |
|---|---|---|---|---|
| Tier 0 | Developer's machine    | Every `git commit` | sub-second     | 0           |
| Tier 1 | Managed DevOps Pool    | Every push to any branch | ~60–120s | low         |
| Tier 2 | Managed DevOps Pool    | PR open/push + merge to main/develop/release/* | ~5–10 min | full        |

## Which scanners run in each tier

| Scanner               | Tier 0 (pre-commit) | Tier 1 (push) | Tier 2 (PR + merge) |
|---|:---:|:---:|:---:|
| Gitleaks (secrets)             | yes | yes | yes |
| Semgrep (secrets + CI rules)   | yes | yes | — superseded by full |
| Semgrep (full OWASP + CWE-25)  |  —  |  —  | yes |
| Checkov (secrets + Dockerfile) | yes | yes | — superseded by full |
| Checkov (all frameworks)       |  —  |  —  | yes |
| tfsec (Terraform only)         |  —  |  —  | yes |
| Trivy fs (vuln + license + misconfig) |  —  |  —  | yes |
| OWASP Dependency-Check         |  —  |  —  | yes |
| SonarQube + Quality Gate       |  —  |  —  | yes |
| Trivy image scan               |  —  |  —  | yes (post-build) |
| Syft SBOM + cosign sign        |  —  |  —  | yes (post-build) |
| OWASP ZAP DAST                 |  —  |  —  | yes (post-deploy, warn-only) |
| Defender for DevOps SARIF upload |  —  | yes | yes |

## What this means for a developer's day

1. Dev writes code, runs `git commit`. **Tier 0** runs locally in < 1s. If a credential leaks or a Dockerfile is misconfigured, the commit is blocked. Catch happens before the credential ever leaves the dev's laptop.

2. Dev pushes the feature branch. **Tier 1** runs on the managed pool — Gitleaks, Semgrep (secrets), Checkov (secrets + Dockerfile). ~90 seconds. Build status on the branch reflects pass/fail. No SonarQube, no SCA, no container build — those wait.

3. Dev opens a PR (or marks a draft PR as ready). **Tier 2** runs: full Semgrep, full Checkov, tfsec, Trivy fs, OWASP DC, SonarQube quality gate, container build + Trivy image + SBOM + cosign. Plus DAST against the deployed dev env (warn-only). Branch policy blocks merge until Tier 2 + reviewers pass.

4. PR merges to `main`. **Tier 2 + Deploy** runs on `main`: same security scans + deploy stage + DAST. SBOMs and signatures attached to the pushed image.

## What gates the merge (branch policy)

Branch policy on `main` and `develop` enforces:

- PR is required (no direct pushes to protected branches)
- The Tier 2 pipeline must succeed on the merge commit (build validation policy)
- At least 1 reviewer must approve
- All PR comments must be resolved
- A "Status check" named `security/sonarqube` (posted by SonarQube extension) must be green
- Any change to `.security/suppressions.yml` requires Security team review

See [policies/branch-policies/main.policy.json](../policies/branch-policies/main.policy.json) for the canonical schema. Applied automatically by `scripts/apply-branch-policy.ps1`.

## Detection: how `runFullSecurityScan` is computed

In `templates/variables/common.yml`:

```yaml
runFullSecurityScan: $[ or(
  eq(variables['Build.Reason'], 'PullRequest'),
  in(variables['Build.SourceBranch'], 'refs/heads/main', 'refs/heads/develop'),
  startsWith(variables['Build.SourceBranch'], 'refs/heads/release/')
) ]
```

So `runFullSecurityScan = True` for: PR builds, plus pushes to `main`, `develop`, or `release/*`. Everything else runs fast scans only.

Full-scan jobs check this at runtime:

```yaml
condition: and(succeeded(), eq(variables.runFullSecurityScan, 'True'))
```

The compile-time `${{ if parameters.enableXxx }}` flags decide whether a job exists at all in the YAML (opt-in/opt-out per repo). The runtime `condition` decides whether an *existing* job actually runs (tier gating).

## How to force a full Tier 2 run before opening a PR

Open a **Draft PR**. ADO treats it as a PR for build-trigger purposes, so Tier 2 fires. When green, mark Ready for Review. This is the supported way to get pre-PR full-scan feedback.

## Edge cases

| Scenario | Behaviour |
|---|---|
| Push only changes docs (`**/*.md`, `docs/**`) | Pipeline skipped entirely (path exclude on trigger). |
| 5 rapid pushes in a row | `batch: true` coalesces into 1 run on the latest commit. |
| Build fails on Tier 1 then dev pushes a fix | New Tier 1 run; PR build is unaffected until a PR exists. |
| Force-push to a PR branch | `queueOnSourceUpdateOnly: true` + `resetOnSourcePush: true` re-runs Tier 2 and resets reviewer votes. |
| Push to `release/1.2.x` | Tier 1 + Tier 2 (because of the `startsWith refs/heads/release/` branch). |
| Hotfix direct push to `main` (admin override) | Tier 1 + Tier 2 still run on the push. Don't do this; use a PR. |

## Cost estimate at 350 repos

Rough back-of-envelope (assume 3 active pushes/dev-day × 8 devs × 350 repos = 8,400 pushes/day):

- Tier 1 only: 3 cheap jobs × ~90s = ~5 agent-minutes/push -> ~700 agent-hours/day for everything
- Tier 2 (~1 PR per 5 pushes): 8 heavy jobs × ~8 min = ~64 agent-minutes/PR -> ~1,800 agent-hours/day
- Total: ~2,500 agent-hours/day at peak

Compared to "scan everything on every push" (the other team's approach): ~6,700 agent-hours/day — **2.7× more** for the same security coverage.
