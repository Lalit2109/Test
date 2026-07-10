# Backlog

Parked items — not scheduled, just tracked so they aren't lost.

## Scanner overlap / redundancy cleanup

Full analysis done 2026-07-10. Summary of overlapping coverage across `templates/jobs/*`:

- **Dependency/SCA (highest priority)**: Trivy fs's `vuln` scanner and OWASP Dependency-Check
  both scan the same manifests/lockfiles for known CVEs, both enforcing (`failOnCVSS 7` /
  `SEVERITY_FAIL_LEVEL`), no warn-only split. Dependency-Check is also the slowest/flakiest job
  (NVD rate-limiting). Candidate: demote one to `warnOnly`, same pattern already used for
  tfsec vs. Checkov (see `templates/jobs/iac-tfsec.yml`).
- **Secrets detection (4-way)**: Gitleaks (fast), Semgrep `p/secrets` config (fast), Checkov's
  `secrets` framework (fast **and** full), MSDO `categories: secrets` (aggregate step). Likely
  intentional defense-in-depth, but four tools flagging the same finding differently could be
  confusing in the summary report.
- **IaC/misconfig (3-way, Terraform)**: Checkov full, tfsec (already documented as
  informational/overlapping via `warnOnly: true`), and Trivy fs's `misconfig` scanner (not
  currently documented as overlapping with anything).
- **SAST/code quality (up to 3-way)**: Semgrep quick + Semgrep full + SonarQube, plus MSDO's
  bundled ESLint+SDL/Bandit analyzers under `categories: code`. Likely intentional
  (different detection techniques), but worth knowing about when triaging noisy PRs.

Not overlapping / keep as-is: Gitleaks is the only scanner that inspects git *history* (not just
working tree); Trivy's `license` scanner is unique; Checkov's `azure_pipelines` framework is unique.

**Next step (not started)**: decide which of the above to trim/demote, starting with
Trivy vs. Dependency-Check since it's the cleanest duplicate with no documented rationale.

## Gitleaks false-pass — seen once, not reproduced

2026-07-10: a live run logged `fatal: not a git repository (or any of the parent
directories): .git` followed immediately by `no leaks found` (exit 0) in
`secrets_gitleaks`. Root cause: `gitleaks detect`'s default mode shells out to
`git log -p`; when that subprocess fails, gitleaks treats it as zero commits
scanned rather than an error, so the zero-secrets gate silently passes instead
of failing loudly. A fix (`--no-git`, scan the working tree directly instead of
git history) was drafted but not applied — a subsequent run succeeded without
any template change, so the trigger wasn't pinned down (possibly a one-off
checkout/agent quirk rather than a persistent one).

**Next step (not started)**: if this recurs, apply `--no-git` to
`templates/jobs/secrets-gitleaks.yml`'s `gitleaks detect` command. Trade-off:
narrows the scan to current-state secrets only, not historical commits — the
right scope for a merge-blocking gate, but worth calling out since Gitleaks is
otherwise the only scanner in this pipeline that inspects git history at all.
