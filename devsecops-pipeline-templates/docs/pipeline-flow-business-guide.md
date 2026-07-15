# DevSecOps pipeline — business guide

**Word version:** [pipeline-flow-business-guide.docx](pipeline-flow-business-guide.docx) (regenerate: `python3 scripts/md-to-business-docx.py`)

**Audience:** Product owners, delivery managers, architects, audit/compliance  
**Purpose:** Explain what runs automatically, when it blocks delivery, and how the platform stays consistent across many repositories  
**Platform version:** Template tag `v1` (pin in consumer `azure-pipelines.yml`)

---

## 1. Executive summary (30 seconds)

We use **one central security platform** (pipeline templates + scripts) and **many thin application repositories** (your Terraform or app code only).

Every code change is scanned for **secrets**, **misconfigured infrastructure**, and (for applications) **vulnerable dependencies** and **code quality**.  

Scans are **fast on feature branches** and **full before merge to main/develop** or on protected branches.  

Findings at **High/Critical** severity **block the pipeline** unless Security has approved an exception in `.security/suppressions.yml`.

---

## 2. Two repositories — who owns what

```mermaid
flowchart LR
  subgraph consumer["Your project repository"]
    CODE["Terraform / application code"]
    YAML["azure-pipelines.yml (~15 lines)"]
    SUPP[".security/suppressions.yml"]
  end
  subgraph platform["Platform repository (shared)"]
    TPL["Pipeline templates"]
    SCR["Scripts — gates, SARIF summary"]
    POL["Policies — e.g. Checkov custom rules"]
  end
  YAML -->|"extends + pinned tag"| TPL
  consumer -->|"checkout: self"| AGENT
  platform -->|"checkout: platform repo"| AGENT["Azure DevOps agent"]
  AGENT --> CODE
  AGENT --> SCR
```

| Item | Your repo | Platform repo |
|------|-----------|---------------|
| Business logic / Terraform | Yes | No |
| `azure-pipelines.yml` entry point | Yes | No |
| Scanner definitions & versions | No | Yes |
| Pass/fail gate logic | No | Yes |
| Org-wide IaC policies | No | Yes |
| False-positive suppressions | Yes (per project, reviewed) | No |

**Why this matters for the business:** Security improvements ship **once** on the platform repo; all projects pick them up when the platform tag is bumped — no copying tooling into 350 repos.

---

## 3. How a run starts

```mermaid
sequenceDiagram
  participant Dev as Developer
  participant ADO as Azure DevOps
  participant Plat as Platform templates
  participant Agent as Build agent

  Dev->>ADO: Push or open PR
  ADO->>Plat: Load templates (pinned tag e.g. v1)
  ADO->>Agent: Start pipeline
  Agent->>Agent: Checkout your repo (application code)
  Agent->>Agent: Checkout platform repo (scripts/policies)
  Agent->>Agent: Run security jobs in parallel
  Agent->>Agent: Aggregate results + report
```

**Pinned version:** Each consumer declares `ref: refs/tags/v1` (or similar). Everyone on `v1` behaves the same until Platform releases `v2` and projects opt in.

**First-time setup:** Azure DevOps asks once to **authorize** access to the platform repository.

---

## 4. Fast vs full scans — when each runs

This is the main “cadence” story for stakeholders.

| Trigger | Mode | Business meaning |
|---------|------|------------------|
| Push to a **feature branch** | **Fast** | Quick feedback while coding; fewer minutes on the agent |
| **Pull request** to `main` or `develop` | **Full** | Merge gate — complete security evidence |
| **Push** to `main`, `develop`, or `release/*` | **Full** | Protected-branch quality + deploy paths |

```mermaid
flowchart TD
  START["Pipeline triggered"] --> Q{"PR or protected branch?"}
  Q -->|No — feature push| FAST["Fast scans only"]
  Q -->|Yes| FULL["Fast + full scans"]
  FAST --> AGG["Aggregate & publish reports"]
  FULL --> AGG
  FULL --> EXTRA["Extra stages e.g. Terraform plan, deploy, DAST"]
```

### Fast scans (every push)

| Check | What it protects against |
|-------|---------------------------|
| **Gitleaks** | Passwords, API keys, tokens committed in Git |
| **Checkov (light)** | Risky Dockerfile patterns |
| **Semgrep** | **Feature-branch pushes only** (application stacks) — secret/CI issues plus OWASP Top 10/CWE-style code issues (both rulesets merged into this one job). Doesn't run on PR/main/develop/release — SonarQube is the SAST authority there, so running both would just duplicate findings |

### Full scans (PR + protected branches)

Gitleaks and Checkov (light) continue to run here too. Additionally:

| Check | Stack | What it protects against |
|-------|-------|---------------------------|
| **Checkov (full)** | **Terraform only** | Terraform, Bicep, ARM, Kubernetes, pipeline misconfiguration. Other stacks only get the `azure_pipelines` check — they don't carry these file types |
| **tfsec** | **Terraform only** | Deep Terraform security rules |
| **Trivy** | Applications | Vulnerable libraries, bad licenses |
| **OWASP Dependency-Check** | Applications, **opt-in** | CVEs in dependencies (strong on Java/.NET) — off by default, overlapped Trivy for the same CVEs and is the slowest/flakiest job (NVD rate limiting) |
| **SonarQube** | Applications | Bugs, vulnerabilities, coverage & quality gate, OWASP/CWE-style code issues |
| **OWASP ZAP** | Optional URL configured | Basic runtime security of deployed Dev URL |

**Terraform projects** intentionally skip application scanners (no Sonar/Semgrep/Dependency-Check on pure IaC repos).

---

## 5. End-to-end flow — Terraform project

Typical for infrastructure repositories.

```mermaid
flowchart TB
  subgraph S1["Stage 1 — SecurityScan"]
    direction TB
    GL["Gitleaks — secrets"]
    CKF["Checkov fast"]
    CKFULL["Checkov full — PR/main only"]
    TF["tfsec — PR/main only"]
    AGG["Aggregate SARIF + summary + Defender upload"]
    GL --> AGG
    CKF --> AGG
    CKFULL --> AGG
    TF --> AGG
  end
  subgraph S2["Stage 2 — TerraformPlan — full only"]
    PLAN["init · fmt · validate · plan"]
  end
  subgraph S3["Stage 3 — TerraformApply — main only"]
    APPLY["Apply approved plan to environment"]
  end
  S1 --> S2
  S2 --> S3
```

| Stage | Runs when | Blocks delivery if |
|-------|-----------|-------------------|
| SecurityScan (fast jobs) | Every push | Secrets found; high/critical IaC issues |
| SecurityScan (full jobs) | PR / main / develop / release | Same, stricter IaC coverage |
| TerraformPlan | Full mode only | Plan fails, validate fails, fmt drift |
| TerraformApply | Full mode + **main branch only** | Apply fails (uses approval environment) |

**Apply is not run on PRs** — only plan and security evidence for review.

---

## 6. End-to-end flow — application project (.NET example)

```mermaid
flowchart TB
  subgraph SEC["Stage 1 — SecurityScan"]
    J1["Parallel: Gitleaks · Semgrep · Checkov · …"]
    J2["Full-only: Sonar · Trivy · OWASP DC · …"]
    AGG["Aggregate reports"]
    J1 --> AGG
    J2 --> AGG
  end
  subgraph DEP["Stage 2 — Deploy — main + full only"]
    DPL["Deploy to Dev/Test environment"]
  end
  subgraph DAST["Stage 3 — DAST — optional URL"]
    ZAP["OWASP ZAP baseline"]
  end
  SEC --> DEP
  DEP --> DAST
```

---

## 7. Inside one security job (simple view)

Each scanner job follows the same pattern:

```mermaid
flowchart LR
  A["Checkout your code"] --> B["Checkout platform scripts"]
  B --> C["Install scanner tool"]
  C --> D["Run scan → SARIF file"]
  D --> E["Severity gate"]
  E --> F["Publish artifact"]
```

**Severity gate (business rule):**  
Fail the job if there is a finding at **High or Critical** that is **not** listed in `.security/suppressions.yml`.  
For dependency issues, we prefer to fail only when a **fix exists** (avoid blocking on issues vendors have not patched yet).

---

## 8. Aggregate stage — single place for evidence

After parallel scans, one job **Aggregate SARIF + summary**:

1. Downloads SARIF files from all scanner jobs  
2. Builds **security-summary.md** (human-readable counts per tool)  
3. Runs **Microsoft Defender for DevOps** → produces **`msdo.sarif`** for central cloud visibility  
4. Publishes the summary as its own artifact for auditors and triage — raw SARIF isn't re-published here, it stays in each scanner's own artifact (`sarif-<scanner>-N`) to avoid storing the same bytes twice  

```mermaid
flowchart LR
  SARIF1["gitleaks.sarif"] --> AGG["Aggregate job"]
  SARIF2["checkov.sarif"] --> AGG
  SARIF3["tfsec.sarif"] --> AGG
  AGG --> SUM["security-summary.md"]
  AGG --> MSDO["msdo.sarif → Defender"]
  AGG --> BUNDLE["security-summary artifact"]
```

---

## 9. What can block a release?

| Situation | Typical outcome |
|-----------|-----------------|
| Secret detected in Git | **Blocked** — rotate credential, remove from history |
| High/Critical IaC misconfiguration | **Blocked** — fix Terraform/Docker/K8s |
| High/Critical vulnerable dependency (fix available) | **Blocked** — upgrade package |
| SonarQube quality gate failed (apps) | **Blocked** — fix new issues on new code |
| ZAP findings (initial rollout) | **Warning** — tighten to block later |
| Approved suppression on file | **Allowed** — must have Security review |
| Feature branch push | Fast checks only; may not run deploy/apply |

---

## 10. Exceptions and governance

- File: **`.security/suppressions.yml`** in the project (under `sourcePath` if using a monorepo subfolder).  
- Records: which rule/CVE to ignore, reason, expiry.  
- **Security team approval** required for suppressions (see adoption guide / exceptions process).  
- Compliance reporting can flag repos with many suppressions or disabled scanners.

---

## 11. Roles and responsibilities

| Role | Responsibility |
|------|----------------|
| **Platform / DevSecOps** | Own template repo, scanner versions, org policies, tags `v1`/`v2`, bulk onboarding |
| **Project team** | Fix findings, maintain suppressions with justification, keep `azure-pipelines.yml` parameters accurate |
| **Security / InfoSec** | Approve suppressions, tune severity thresholds, consume Defender + SARIF for audit |
| **Release management** | Ensure branch policies require PR + green pipeline on `main` |

---

## 12. Reporting and audit trail

| Evidence | Where to find it |
|----------|------------------|
| Per-scanner machine output | Pipeline artifacts `sarif-<scanner>` |
| Combined summary | `security-summary-<buildId>` artifact → `security-summary.md` |
| Microsoft cloud view | Defender for DevOps (`msdo.sarif`) |
| Terraform plan | `tfplan-<buildId>` artifact (full runs) |
| Sonar history | SonarQube portal (applications) |

---

## 13. Onboarding a new repository (business view)

1. Platform runs bulk onboard (or manual PR).  
2. Consumer gets thin **`azure-pipelines.yml`** pointing at platform tag.  
3. Optional **`.security/suppressions.yml`** placeholder.  
4. First pipeline run → authorize platform repo if prompted.  
5. Team fixes findings within agreed window (e.g. 2 weeks).  
6. Branch policy: PR must pass pipeline before merge.

No copy of `scripts/` or `templates/` into the project repo.

---

## 14. FAQ for business stakeholders

**Q: Why do we use many scanners?**  
A: Each tool targets a different risk (secrets vs Terraform vs libraries vs code). Overlap is intentional for coverage; Terraform repos use a smaller set.

**Q: Why did my feature branch pass but PR fail?**  
A: PRs run the **full** battery. Feature pushes run **fast** checks only.

**Q: Can a team turn off security?**  
A: Not from the consumer YAML for core checks. Changes require platform template change and Security approval.

**Q: How do we upgrade security rules org-wide?**  
A: Release a new platform tag (`v2`) and update consumer `ref:` — controlled rollout.

**Q: Where do scripts live?**  
A: Only in the **platform repository**, checked out automatically each run — not in each application repo.

**Q: What is `msdo.sarif`?**  
A: A consolidated report sent to **Microsoft Defender for DevOps** for leadership and AppSec dashboards — separate from individual scanner files.

---

## 15. Technical appendix (for architects — optional slide)

### A. Checkout layout on the agent

| Checkout | Typical path on Linux agent |
|----------|----------------------------|
| Your repository (`self`) | `.../s/` — `Build.SourcesDirectory` |
| Platform templates (`path: _platform`) | `.../_platform/` — under `Pipeline.Workspace` |

Scripts resolve to: `$(Pipeline.Workspace)/_platform/scripts/` (not under `/s/`).

### B. Consumer entry YAML (minimal)

```yaml
resources:
  repositories:
    - repository: devsecops-templates
      type: git
      name: <Project>/<PlatformRepoName>
      ref: refs/tags/v1

extends:
  template: templates/pipelines/terraform.yml@devsecops-templates
  parameters:
    sourcePath: .
    projectName: my-service
```

Resource alias **`devsecops-templates`** must match the template checkout step (org may rename the Git repo display name in `name:` only).

### C. Stacks available

| Template | Typical use |
|----------|-------------|
| `terraform.yml` | IaC-only repos |
| `dotnet.yml` / `node.yml` / `java.yml` / `react.yml` | Application stacks |
| `generic.yml` | Custom build scripts |

---

## 16. Suggested presentation order (slides)

1. Executive summary (Section 1)  
2. Two-repo model diagram (Section 2)  
3. Fast vs full table (Section 4)  
4. Terraform **or** Application flow — pick one for your audience (Section 5 or 6)  
5. What blocks release (Section 9)  
6. Evidence & Defender (Section 8 + 12)  
7. Governance & roles (Sections 10–11)  
8. FAQ (Section 14)  
9. Appendix only if technical audience asks (Section 15)

---

*Document maintained with `devsecops-pipeline-templates`. For engineers: [consumer-pipeline.md](consumer-pipeline.md).*
