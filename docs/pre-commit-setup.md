# Pre-commit hooks (optional Tier 0)

Catch issues *before* they hit CI. Pre-commit hooks run on the developer's machine in seconds and burn zero CI minutes.

## Install (per dev, one-time)

```bash
pip install pre-commit
# from your repo root, after copying docs/examples/.pre-commit-config.yaml to .pre-commit-config.yaml:
pre-commit install
```

## What it catches

| Hook            | Catches |
|---|---|
| Gitleaks        | Credentials, API keys |
| Semgrep         | OWASP secrets + CI safety rules |
| Checkov         | Dockerfile + secrets misconfigs |
| Standard hooks  | Trailing whitespace, EOF, YAML syntax, merge conflict markers, accidental private keys |

## How it interacts with CI

| Event | Pre-commit runs | Tier 1 CI runs | Tier 2 CI runs |
|---|:---:|:---:|:---:|
| `git commit` (local) | yes | no | no |
| `git push` to feature branch | no (already ran) | yes | no |
| Open PR / push to PR | no | yes | yes |
| Merge to main/develop | no | yes | yes |

Pre-commit is optional but strongly recommended. The platform CI still runs Tier 1 on every feature push as a backstop for devs who skipped pre-commit.

## Bypass (use sparingly)

```bash
git commit --no-verify -m "msg"   # skip pre-commit
```

Skipping locally is fine for WIP commits. CI Tier 1 will still catch problems on push.

## Recommended rollout

We ship `.pre-commit-config.yaml` alongside the `azure-pipelines.yml` PR from `bulk-onboard.ps1`. Teams adopt it voluntarily; we measure adoption in the weekly compliance report by checking `.pre-commit-config.yaml` presence.
