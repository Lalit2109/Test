# Branch policies for the two-tier model

The two-tier scan model relies on **branch policies** to actually enforce the gate. Without policy, devs can bypass the PR and push straight to `main`, and Tier 1 alone won't catch everything.

These policies are applied automatically by `scripts/bulk-onboard.ps1` during onboarding, and re-applied/reconciled by `scripts/apply-branch-policy.ps1`.

## Required policies on `main` (and `develop` if used)

| Policy | Setting | Why |
|---|---|---|
| Require a minimum number of reviewers | 1, creator does not count, reset on source push | Standard 4-eyes |
| Build validation                       | DevSecOps pipeline, blocking, expires after 12h, `queueOnSourceUpdateOnly: true` | This *is* the Tier 2 gate. PR cannot complete until pipeline succeeds. |
| Status check                           | `security/sonarqube`, blocking | SonarQube extension posts this from the Tier 2 SonarQube job. Mirrors the build validation but lets Sonar block independently if quality gate fails. |
| Comment requirements                   | All comments resolved before merge | Forces explicit closure of reviewer feedback |
| Required reviewers (path-based)        | Security AD group required when `.security/suppressions.yml` or `azure-pipelines.yml` changes | Suppressions + pipeline contract cannot be changed unilaterally |
| Limit merge types                      | Squash or rebase only (no merge commits) | Linear history is easier to audit |

## Optional but recommended

| Policy | Setting | Why |
|---|---|---|
| Work item linking         | Required (warning, not blocking) | Helps audit which change closes which ticket |
| Automatically include reviewers | Code Owners file present? Use it | Distributes review load |
| Check for linked work items | Warning | Same as above |

## What NOT to enforce

- **Do not** block PR completion on Tier 0 (pre-commit) — pre-commit is local and optional. Tier 1 in CI is the real backstop.
- **Do not** require Tier 2 to pass on a feature branch *before* the PR is opened. Tier 2 wakes up when a PR opens; that's the contract.
- **Do not** require all SARIF findings to be zero. Suppressions + severity threshold do the filtering; otherwise pipeline noise blocks legitimate merges.

## How Tier 1 is enforced when it's not on the destination branch

Tier 1 runs on **every push**, including pushes to feature branches that have no PR open yet. There's no branch policy to enforce there (policies target destination branches). Tier 1 failure does **not** block a future PR by itself — but when the PR opens, Tier 1 + Tier 2 both re-run on the merge commit. A failing Tier 1 then blocks via the build validation policy.

Net effect: Tier 1 on push is **fast feedback for the dev**; Tier 1 on PR is what **gates the merge**. Both run in CI, but they enforce at different points.

## How to deploy the policies

### One-shot for a single repo

```powershell
$env:AZURE_DEVOPS_EXT_PAT = '<pat>'
./scripts/apply-branch-policy.ps1 `
  -OrgUrl https://dev.azure.com/contoso `
  -Project Orders `
  -Repo orders-api `
  -PipelineId 1234
```

### Automatic during bulk onboarding

`bulk-onboard.ps1` calls `Apply-BranchPolicy` for every repo. Re-running the script on a repo that already has policy is a no-op (idempotent reconcile).

## Reconciling drift

The weekly compliance report flags any repo where:

- Branch policy is missing or disabled
- Build validation references a wrong pipeline (e.g. legacy non-DevSecOps pipeline)
- Minimum reviewer count was lowered
- Path-based reviewer policy on `.security/suppressions.yml` is missing

To reconcile in bulk, run `apply-branch-policy.ps1` over the offending repos. It is idempotent.

## Configuring the path-based Security reviewer policy

The platform team must, *once*, look up the AAD group object id for the Security team in ADO and substitute into `policies/branch-policies/security-reviewers.policy.json`:

```bash
SEC_GROUP_ID=$(az devops security group list --query "graphGroups[?displayName=='Security'].descriptor" -o tsv | head -1)
# Then replace __SECURITY_GROUP_ID__ in the policy JSON before applying.
```

Apply with the same `apply-branch-policy.ps1` (extend it to accept a second policy file in v1.1; for v1 apply manually with `az repos policy create`).
