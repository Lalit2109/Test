# DevSecOps platform — overview deck

Slide-style overview suitable for engineering all-hands, InfoSec presentation, or executive readout.

---

## Slide 1 — The problem

- 350+ active Azure Repos across multiple stacks: .NET, Node, Java, React, Terraform, mixed.
- No consistent security gate across repos. Each team did their own (or didn't).
- Drift is exponential: every new repo widens the gap.
- We need: same security baseline everywhere, opt-in friction near zero, exceptions auditable, central visibility for InfoSec.

---

## Slide 2 — The solution in one sentence

**One central Azure DevOps template repo that every project pipeline `extends`. Security stages live in the template, ship to all 350 repos via a single git tag, and run in two tiers — fast on every push, full on every PR.**

---

## Slide 3 — Architecture

```mermaid
flowchart LR
    Devs[350+ project repos<br/>15-line azure-pipelines.yml] -- extends --> Tmpl[Platform/devsecops-pipeline-templates<br/>tag: v1]
    Tmpl --> T1[Tier 1<br/>secrets + fast SAST + fast IaC]
    Tmpl --> T2[Tier 2<br/>full SAST + SCA + IaC + container + SBOM + DAST]
    T1 & T2 --> SARIF[SARIF artefacts]
    SARIF --> DfD[Defender for DevOps<br/>single dashboard]
    SARIF --> Sonar[SonarQube portal]
    Tmpl --> Policy[Branch policy<br/>+ status check<br/>+ exceptions]
```

---

## Slide 4 — What we scan and why

| Layer       | Tool                 | Catches                                            |
|---|---|---|
| Secrets     | Gitleaks             | Hard-coded creds, API keys                         |
| SAST        | SonarQube + Semgrep  | OWASP Top 10, code smells, hotspots, coverage      |
| SCA         | Trivy + OWASP DC     | Vulnerable + outdated deps, bad licenses            |
| IaC         | Checkov + tfsec      | Terraform/Bicep/ARM/K8s/Dockerfile misconfigs       |
| Container   | Trivy image          | OS + lang CVEs in built images                      |
| SBOM        | Syft + cosign        | Inventory + provenance attestation                  |
| DAST        | OWASP ZAP            | Runtime OWASP Top 10 against dev environment        |

All open-source / Azure-native. No new paid licenses required for v1.

---

## Slide 5 — How developers experience it

```mermaid
sequenceDiagram
    participant Dev
    participant Local
    participant ADO
    participant Sonar
    Dev->>Local: git commit
    Local-->>Dev: Tier 0 hook (< 1s) — secrets, lint
    Dev->>ADO: git push feature/x
    ADO-->>Dev: Tier 1 (~90s) — secrets + fast SAST + IaC
    Dev->>ADO: open PR -> main
    ADO->>Sonar: Tier 2 — full battery (~8min)
    Sonar-->>ADO: quality gate result
    ADO-->>Dev: PR build status + inline Sonar comments
    Dev->>ADO: PR merged
    ADO-->>ADO: Tier 2 + Deploy + DAST
```

- Local commits: instant feedback.
- Feature push: 90s feedback.
- PR open: full battery before review.
- Merge: deploy + DAST.

---

## Slide 6 — Rollout plan (4-phase, 9 weeks to 90% coverage)

| Phase | Weeks | What                                    | Repos onboarded |
|---|---|---|---|
| 0 — Foundations | 1–2 | SonarQube + Defender for DevOps + template v1.0.0 | 0 |
| 1 — Pilot       | 3–4 | 6–8 representative repos, tune gates       | 8 |
| 2 — Waves       | 5–8 | Bulk-onboard 50 repos/week via script       | ~350 |
| 3 — Enforce     | 9+  | Weekly compliance report, auto-flag laggards | steady state |

Onboarding cost per repo: **one merged PR by the project team** (the platform team produces the PR). Everything else is automated.

---

## Slide 7 — Cost & capacity

At 350 repos, with two-tier model:

- ~2,500 agent-hours/day on the Managed DevOps Pool at peak
- vs ~6,700 agent-hours/day if everything ran on every push (2.7x more)
- vs ~700 agent-hours/day if PR-only (1/4 the cost but slower feedback)

The two-tier model is the sweet spot: ~3x cheaper than naive scan-everything, fast-enough feedback to avoid the "wait until PR" trap.

---

## Slide 8 — What InfoSec gets

- **Single dashboard, no added license**: findings + coverage + compliance across all 350 repos in a Log Analytics-backed Azure Workbook (Gitleaks/Semgrep/Trivy/Checkov/tfsec/OWASP DC/ZAP SARIF, all open source) — see [reporting.md](../devsecops-pipeline-templates/docs/reporting.md). `MicrosoftSecurityDevOps@1` → Defender for DevOps stays wired up too where that paid plan is already licensed, but the Workbook is the one that matches the "no new paid licenses" story below.
- **Provable coverage**: weekly compliance report (CSV + Teams post, also queryable in the Workbook) lists every repo with: pipeline present? template ref pinned? branch policy active? last build green? suppressions count?
- **Auditable exceptions**: every suppression carries a `reason`, `owner`, `expires`. Expired suppressions stop being honoured automatically.
- **SBOMs everywhere**: ready to answer "are we affected by CVE-202x-yyyy?" in minutes, not days.
- **Signed images**: cosign signature + SBOM attestation on every container in ACR.

---

## Slide 9 — What teams gain

- Zero security setup in new repos. Inherit the template, done.
- Local pre-commit hooks catch the embarrassing stuff before push.
- Inline Sonar comments on PRs — context-aware, not a 200-line report email.
- Suppression process with a documented expiry — no permanent FP backlog.
- Single source of truth: when the platform team patches a scanner CVE, all 350 repos get the fix on the next build.

---

## Slide 10 — Risks & mitigations

| Risk | Mitigation |
|---|---|
| Scanner noise floods PRs | Tuned in pilot, Tier 1/Tier 2 split keeps Tier 1 deliberately small |
| Teams disable scanners via `enableXxx: false` | Compliance report flags every disabled scanner with owner |
| Suppressions become a permanent dumping ground | 90-day max expiry, weekly stale-suppression report |
| Managed pool capacity saturated | Tier separation reduces load; batching coalesces rapid pushes |
| Template breakage blocks 350 repos | Consumers pin to `v1` major tag; we ship `v1.x.y` patches; rollback = move `v1` tag back |
| Single platform engineer leaves | Template is plain YAML + bash + PowerShell; all in git; runbooks in `docs/` |

---

## Slide 11 — Next 90 days

1. Stand up SonarQube + Defender for DevOps (week 1–2).
2. Pilot on 6–8 repos (week 3–4).
3. Onboard waves 1–4 (weeks 5–8) covering ~350 repos.
4. Weekly compliance report live (week 5).
5. v1.1: pre-commit hook adoption metric + license deny-list enforcement (week 12).

---

## Slide 12 — Asks

- InfoSec: confirm quality gate thresholds, name the Security AD group for suppression reviews.
- Engineering managers: 2-week SLA on merging the auto-PR for repos in your area.
- Finance/budget: confirm SonarQube Developer Edition licence (or sign-off on staying with Community + downgrade to no PR decoration).
- Platform leadership: sanction the Managed DevOps Pool capacity bump (~30 parallel agents).

---

## Appendix — links

- Template repo: `Platform/devsecops-pipeline-templates`
- Security matrix: [security-matrix.md](security-matrix.md)
- Scan execution model: [scan-execution-model.md](scan-execution-model.md)
- Adoption guide for teams: [adoption-guide.md](adoption-guide.md)
- Exceptions process: [exceptions.md](exceptions.md)
- Pilot runbook: [runbook-pilot.md](runbook-pilot.md)
- Rollout runbook: [runbook-rollout-waves.md](runbook-rollout-waves.md)
- Branch policy: [branch-policy.md](branch-policy.md)
- Reporting (Log Analytics + Workbook): [devsecops-pipeline-templates/docs/reporting.md](../devsecops-pipeline-templates/docs/reporting.md)
