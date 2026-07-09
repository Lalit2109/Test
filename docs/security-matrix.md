# DevSecOps security control matrix

Authoritative mapping of threats and security domains to the controls, scanners, evidence artefacts, and enforcement points implemented by the platform pipeline.

Audience: InfoSec, audit, project teams that need to evidence controls.

Last updated: aligned with template `v1.0.0`.

---

## 1. Coverage map — security domain x control x scanner

| Domain                | Control                                | Scanner / mechanism                | Where it runs (tier)   | Gate (default)                | Evidence artefact                |
|---|---|---|---|---|---|
| Hard-coded secrets    | Detect committed credentials           | Gitleaks                            | Tier 0 + Tier 1 + Tier 2 | Block on any finding         | `gitleaks.sarif`                  |
| Hard-coded secrets    | Detect API keys in pre-commit          | Pre-commit hook (`detect-private-key`, Gitleaks) | Tier 0 (local) | Block commit | n/a (local) |
| SAST — fast feedback  | OWASP secrets + CI safety              | Semgrep (Tier 1 ruleset)            | Tier 1                  | Block on HIGH/CRITICAL       | `semgrep.sarif`                   |
| SAST — full coverage  | OWASP Top 10 + CWE Top 25              | Semgrep (Tier 2 ruleset)            | Tier 2                  | Block on HIGH/CRITICAL       | `semgrep-full.sarif`              |
| SAST — code quality   | Bugs, code smells, security hotspots, coverage | SonarQube + Quality Gate    | Tier 2                  | Quality gate must pass on new code | SonarQube portal + status check `security/sonarqube` |
| SCA — vulnerabilities | OS + lang dep vulns (npm/Maven/NuGet/pip/Go) | Trivy fs                       | Tier 2                  | Block on HIGH/CRITICAL with fixed version | `trivy-fs.sarif`, `trivy-fs.json` |
| SCA — vulnerabilities | Deep CVE check + CVSS scoring          | OWASP Dependency-Check              | Tier 2                  | Block on CVSS >= 7           | `dependency-check.sarif`, HTML report |
| SCA — licensing       | Detect non-compliant OSS licenses (GPL/AGPL) | Trivy fs (license scanner)    | Tier 2                  | Warn -> block in v1.1        | `trivy-fs.json`                   |
| IaC — Terraform/Bicep/ARM/K8s/Dockerfile | Best-practice misconfig    | Checkov (full frameworks)           | Tier 2                  | Block on HIGH/CRITICAL       | `checkov-full.sarif`              |
| IaC — Dockerfile fast | Base image, USER, COPY, secrets        | Checkov (Tier 1 subset)             | Tier 1                  | Block on HIGH/CRITICAL       | `checkov.sarif`                   |
| IaC — Terraform deep  | Cloud-specific best practice (second opinion) | tfsec                         | Tier 2 (terraform stack) | Warn-only initially         | `tfsec.sarif`                     |
| IaC — custom policy   | Org-specific rules (e.g. no public storage) | Checkov custom checks          | Tier 2                  | Block on HIGH/CRITICAL       | `checkov-full.sarif`              |
| Container — image vuln | OS + lang vulns in built image        | Trivy image                         | Tier 2 (post-build)     | Block on HIGH/CRITICAL with fix | `trivy-image.sarif`              |
| Supply chain — SBOM   | Machine-readable inventory             | Syft (CycloneDX + SPDX)             | Tier 2 (post-build)     | Generation required          | `*.cyclonedx.json`, `*.spdx.json` in ACR |
| Supply chain — provenance | Image signing + SBOM attestation   | cosign (sigstore)                   | Tier 2 (post-build)     | Signature required           | OCI signature alongside image     |
| DAST — runtime        | OWASP Top 10 against deployed Dev      | OWASP ZAP baseline                  | Tier 2 (post-deploy)    | Warn-only (sprint 1–2)       | `zap.sarif`, HTML report          |
| Cloud posture (CSPM)  | Runtime misconfig of Azure resources   | Defender CSPM                       | Continuous (Azure)      | Recommendations              | Defender for Cloud portal         |
| Container runtime     | Threat detection on AKS / ACI          | Defender for Containers             | Continuous (Azure)      | Alerts                       | Defender for Cloud portal         |
| Aggregation           | Single pane of glass across 350 repos | Microsoft Defender for DevOps + SARIF | Tier 1 + Tier 2       | Visibility only              | Defender for Cloud > DevOps page  |

---

## 2. OWASP Top 10 (2021) -> control coverage

| OWASP Top 10                            | Primary scanner       | Secondary | Notes |
|---|---|---|---|
| A01 Broken Access Control                | Semgrep + SonarQube   | DAST (ZAP) | Mostly code review; ZAP catches missing authz at endpoints |
| A02 Cryptographic Failures               | Semgrep + Trivy + Sonar | Checkov | Weak crypto rules in Semgrep + Sonar; misconfigured TLS in Checkov |
| A03 Injection                            | Semgrep + SonarQube   | DAST    | OWASP Top-10 ruleset covers SQLi/XSS/LDAPi etc. |
| A04 Insecure Design                      | (manual review)       | Sonar   | No tool fully covers this; tracked via threat modeling |
| A05 Security Misconfiguration            | Checkov + Trivy misconfig | tfsec | IaC scanners are primary |
| A06 Vulnerable & Outdated Components     | Trivy fs + Dep-Check + Trivy image | Container scan | Three overlapping SCA layers |
| A07 Identification & Auth Failures       | Semgrep + SonarQube   | DAST | JWT/session pattern rules |
| A08 Software & Data Integrity Failures   | cosign + SBOM         | Trivy   | Signed images + verified deps |
| A09 Security Logging & Monitoring Failures | (operational)       | n/a     | Out of scope for build pipeline; covered by App Insights / Defender |
| A10 SSRF                                 | Semgrep + SonarQube   | DAST    | URL fetch pattern rules |

---

## 3. CIS Benchmark alignment (Azure)

| CIS Azure section                | Implemented by                                | Pipeline check                    |
|---|---|---|
| 1.x Identity & Access Management | Azure policy + manual review                  | n/a (cloud-side)                  |
| 2.x Defender for Cloud           | Defender CSPM enabled per subscription        | Runbook: [runbook-defender-for-devops.md](runbook-defender-for-devops.md) |
| 3.x Storage Accounts             | Checkov custom rule `CKV_PLAT_1`              | Checkov full frameworks (Tier 2)  |
| 5.x Logging & Monitoring         | Defender for DevOps + Log Analytics           | n/a (cloud-side)                  |
| 7.x Virtual Machines             | Checkov + Trivy fs                            | Checkov + Trivy (Tier 2)          |
| 8.x Key Vault                    | Checkov                                       | Checkov (Tier 2)                  |
| 9.x AppService                   | Checkov                                       | Checkov (Tier 2)                  |

---

## 4. Severity gate model

Every scanner emits SARIF; `scripts/severity-gate.sh` decides pass/fail using one rule:

> Fail the build when SARIF contains any finding at >= `SEVERITY_FAIL_LEVEL` (default HIGH) that is *not* in `.security/suppressions.yml`. For SCA scanners, additionally require a fixed version to exist (`FAIL_ON_FIXED_ONLY=true`) — we don't block on issues no one can fix today.

Override per repo only via:

1. `.security/suppressions.yml` — requires Security review (see [exceptions.md](exceptions.md)).
2. Pipeline parameter `enableXxx: false` — disables a scanner entirely; only allowed for documented legacy stacks where the scanner does not function. Compliance report flags any repo using this.

---

## 5. Evidence & retention

| Artefact                          | Retention                  | Where                          |
|---|---|---|
| SARIF per scanner per build       | Pipeline retention (90d)   | Build artifacts `sarif-*`     |
| Security summary (markdown)       | Pipeline retention (90d)   | `security-bundle-<buildId>`    |
| SBOM (CycloneDX + SPDX)           | Image lifetime in ACR      | Attached to image via OCI ref  |
| cosign signature + attestation    | Image lifetime in ACR      | Attached to image via OCI ref  |
| Quality gate result               | SonarQube lifetime         | SonarQube portal               |
| Defender for DevOps findings      | 90 days hot, 2 years cold  | Defender for Cloud workspace   |
| Compliance report (org-wide)      | 1 year                     | Pipeline artifact + Teams post |

---

## 6. Roles & responsibilities

| Role                  | Owns                                                            |
|---|---|
| Platform team         | Template repo, scanner versions, severity gate, branch policies, bulk-onboarding, compliance reporting |
| Security / InfoSec    | Quality gate definition, suppression approvals, exception expiry tracking, threat model reviews |
| Project teams         | Fixing findings, writing tests for coverage, owning suppressions for their repo, merging onboarding PRs |
| Defender for Cloud admin | CSPM subscription enablement, Defender for DevOps connector authorization |

---

## 7. Out-of-scope (deliberately)

We do **not** in v1 implement:

- IAST (instrumented runtime analysis) — too noisy; revisit if/when Defender for APIs adds it for free.
- Custom Sonar rules — defer until a baseline year of usage data exists.
- Fuzz testing — not justifiable per-repo at 350-repo scale; consider for high-risk repos manually.
- Manual penetration testing — orthogonal; scheduled per the InfoSec calendar, not the pipeline.
- Supply chain attestations beyond SBOM + cosign (e.g. SLSA L3 builders) — defer to v2.
- Hardware-rooted attestation (TPM/HSM signing) — defer to v2 unless compliance demands.

---

## 8. Mapping to common frameworks (reference only — no regulated regime in scope today)

| Framework              | Relevant requirements                           | Pipeline coverage |
|---|---|---|
| ISO 27001 A.14.2       | Secure development lifecycle                    | Full              |
| SOC 2 CC8.1            | Change management                               | Full (PR + policy)|
| NIST SSDF PW.4         | Verify third-party components                   | Full (SCA + SBOM) |
| NIST SSDF PW.7-PW.8    | Test executables (SAST/DAST)                    | Full              |
| NIST SSDF PS.1         | Protect code from unauthorized access           | Branch policy     |
| PCI-DSS 6.3            | Identify security vulns in software development | Full              |
| GDPR Art. 32           | Appropriate technical security measures         | Partial (operational pieces out of scope) |
