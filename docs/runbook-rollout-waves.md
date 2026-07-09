# Runbook: Wave-based rollout for 350+ repos

## Strategy at a glance

- Pilot (week 3–4): 6–8 repos, manual onboarding.
- Wave 1 (week 5):  50 highest-traffic repos.
- Wave 2 (week 6):  next 75 active repos.
- Wave 3 (week 7):  next 100 repos.
- Wave 4 (week 8):  remaining ~125 (incl. dormant repos with relaxed gating).
- Steady state (week 9+): new repos auto-onboarded by repo-creation hook.

Each wave is one execution of `bulk-onboard.ps1` against a curated CSV. Teams have a **2-week SLA** to merge the auto-PR; week 3 escalates to engineering managers, week 4 the platform team merges on their behalf.

## Building the wave CSV

Pull the live repo list from ADO and prioritise by recent commit volume.

```powershell
$repos = az repos list --org $env:ADO_ORG_URL --query "[].{project:project.name,repo:name,size:size}" -o json | ConvertFrom-Json
$repos | Sort-Object -Property size -Descending |
  Select-Object -First 50 project, repo |
  Export-Csv -NoTypeInformation -Path wave-1.csv
```

## Wave execution checklist

For each wave:

- [ ] Slack/Teams announcement 48h in advance to listed teams.
- [ ] Dry run: `./bulk-onboard.ps1 -OrgUrl ... -ReposCsv wave-N.csv -WhatIf`.
- [ ] Execute: `./bulk-onboard.ps1 -OrgUrl ... -ReposCsv wave-N.csv -StateCsv wave-N-state.csv`.
- [ ] Verify state CSV: `Import-Csv wave-N-state.csv | Group-Object status`.
- [ ] Triage `error` rows manually (usually permission or missing default branch).
- [ ] Day +3: chase `done` rows with unmerged PRs.
- [ ] Day +14: escalate unmerged PRs to engineering managers.
- [ ] Day +21: platform team merges remaining PRs.
- [ ] Wave wrap-up review: tool-noise patterns to roll into template v1.x.

## Tracking dashboard schema

`bulk-onboard.ps1` writes a CSV with: `project,repo,status,prUrl,pipelineId,error,timestamp`.

For a Power BI / Excel dashboard, additionally collect (via separate compliance script — see `scripts/compliance-report.ps1`):

| Column                 | Source                                    |
|---|---|
| `pr_status`            | ADO PR API (active / completed / abandoned)|
| `first_green_build`    | ADO Builds API for the new pipeline       |
| `template_version`     | parse from consumer `azure-pipelines.yml` |
| `suppressions_count`   | line count of `.security/suppressions.yml`|
| `last_commit_date`     | ADO repo stats API                         |

## Capacity planning

- Parallel-job quota: budget **20–30 paid Microsoft-hosted parallel jobs** before wave 1. Each pipeline burns 5–6 parallel jobs (one per scanner). At 30 jobs, ~5 pipelines run concurrently. Waves of 50 finish in 1–2 hours of clock time.
- Self-hosted alternative: once cost crosses ~$X/month, move SCA + ZAP onto a small AKS VMSS pool (4 nodes, B-series). Keep SAST/Sonar on MS-hosted for build-time parity.

## Comms templates

### 48h advance Teams post

> Hi team — your repo `Orders/orders-api` is included in DevSecOps wave 2 next Tuesday. A bot PR will open Tuesday morning adding `azure-pipelines.yml` + security scans. **Action: review and merge within 2 weeks.** Adoption guide: <link>. Exception process: <link>. Reply here with blockers.

### Day +14 escalation

> Reminder: PR #1234 onboarding `Orders/orders-api` to DevSecOps has been open 14 days. Per policy, the platform team will merge on <date>. Reply if you need an extension.
