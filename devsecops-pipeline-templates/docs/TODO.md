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
