# Versioning & release process

The template repo is published via **semver git tags**. Consumer repos pin to a major tag (`v1`).

## Tag layout

- `v1.0.0`, `v1.0.1`, ... `v1.x.y` — immutable point releases.
- `v1` — a **moving major tag** that always points to the latest `v1.x.y`. Consumers pin to this.
- `v2` — only when a breaking change ships.

A breaking change is anything that changes parameter names, deletes a job, raises a default gate threshold, or changes scanner output paths.

## Cutting a release

1. PR merged to `main`.
2. Bump `VERSION` file (e.g. `v1.0.1`).
3. CI tags `main` with `v1.0.1`.
4. CI moves the moving major tag `v1` to point at the new commit.
5. Release notes auto-drafted from conventional commits since previous tag.

## Consumer migration (v1 -> v2)

When v2 ships, the bulk-onboard script is rerun with `-TemplateVersion v2` and produces a second PR per repo. Repos can stay on v1 indefinitely as long as v1 receives backports for critical CVEs in scanner versions (target: 6 months overlap).

## Enforcement

- `_self-ci.yml` blocks merges that introduce `refs/heads/*` references in `docs/examples/`.
- `compliance-report.ps1` flags any consumer pinning anything other than `refs/tags/v1` as `wrong-template-ref`.
- The bulk-onboard script always writes `ref: refs/tags/v1`. Manual edits in consumer repos are detected weekly.
