# Exception process

If a security finding is a true false positive, or fixing it is impossible right now, you suppress it in your repo's `.security/suppressions.yml`. Every suppression carries an expiry date and a justification, and the PR touching this file requires approval from the `Security` group.

## File format

```yaml
# .security/suppressions.yml
rules:
  - scanner: semgrep        # or trivy-fs, trivy-image, checkov, tfsec, gitleaks, dependency-check, "*"
    ruleId: javascript.express.security.audit.xss.direct-response-write
    reason: 'False positive — response goes through helmet middleware'
    owner: payments-team
    expires: 2026-09-30

cves:
  - id: CVE-2024-12345
    reason: 'Mitigated upstream via WAF rule SEC-1234'
    owner: platform-security
    expires: 2026-12-31
```

## Rules

- `expires` is mandatory. Maximum 90 days for v1; longer requires a Security review during the approval.
- `reason` must reference a ticket (e.g. `SEC-123`) or a documented decision.
- Past-expiry suppressions are flagged by the weekly compliance report and stop being honoured at the next pipeline run.
- A bare `ruleId: "*"` is not allowed — must target a specific rule.
- Suppressing `gitleaks` findings is **not allowed**. Rotate the credential.

## Workflow

1. Author edits `.security/suppressions.yml` and opens a PR.
2. Branch policy auto-adds `@security-team` as required reviewer when this file is touched (Path-based required reviewer policy — set this up once per repo via `apply-branch-policy.ps1`).
3. Security reviews: scope of suppression, expiry sanity, alternative mitigations.
4. On approval, suppression takes effect on next pipeline run.
5. 14 days before expiry, the compliance report flags it; team must renew or remove.

## How the gate honours suppressions

`scripts/severity-gate.sh` reads the suppressions file and filters SARIF findings before counting blockers:

- `rules[]` matches `(scanner, ruleId)` — `scanner: '*'` matches any tool.
- `cves[]` matches any CVE ID found in the finding payload.

If `yaml` is not installed in the agent (rare), suppressions are silently ignored — the gate fails closed.

## Setting the path-based required reviewer

Once per repo:

```powershell
$env:AZURE_DEVOPS_EXT_PAT = '<pat>'
$repoId = (az repos show --org $org --project $project --repository orders-api --query id -o tsv)
# Use POST /policy/configurations with type 'Required reviewers' and filenamePatterns: ['.security/*']
# Body shipped in policies/branch-policies/security-reviewers.policy.json
```

See [policies/branch-policies/main.policy.json](../policies/branch-policies/main.policy.json) for the canonical schema.
