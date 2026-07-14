# Handling a Gitleaks finding in an old commit

Gitleaks scans full git history (`git log -p`), not just the current working
tree. If a secret was ever committed — even if it was deleted in a later
commit — Gitleaks will keep finding it on every run, and the pipeline's
zero-secrets policy will keep failing the build.

This is a two-part fix: neutralize the secret, then stop the pipeline from
re-flagging it.

## Step 1 — Rotate the credential (always, no exceptions)

Deleting a secret from your code does **not** undo the exposure. The moment it
was committed, anyone with repo access — or a local clone made before the
deletion — already has it. Removing it from a new commit or even rewriting
history only limits *further* exposure; it doesn't undo what already happened.

**Rotate or revoke the actual credential at its source** (cloud provider
console, API dashboard, secrets manager, etc.) before doing anything else.
Nothing in Step 2 matters if you skip this.

## Step 2 — Choose how to handle the pipeline finding

Once the credential is rotated, the old value sitting in git history is
inert — but Gitleaks doesn't know that, so it'll keep failing your builds.
Pick one:

### Option A — Suppress the finding (recommended for most cases)

Keeps your git history intact. Once the credential is rotated, the old value
is harmless noise — you just need Gitleaks to stop re-reporting it.

1. Run Gitleaks locally (or check the pipeline's SARIF output / build log) to
   get the finding's **fingerprint** — a unique ID made of the commit, file,
   line, and rule that found it. It looks something like:

   ```
   a1b2c3d4e5f6...:path/to/file.js:generic-api-key:42
   ```

2. Create a `.gitleaksignore` file at the **root of your repo** (the app
   repo, not the platform templates repo) and add the fingerprint, one per
   line:

   ```
   # .gitleaksignore
   a1b2c3d4e5f6...:path/to/file.js:generic-api-key:42
   ```

3. Commit and push `.gitleaksignore`. Gitleaks reads this file automatically
   from the scanned directory — no pipeline configuration change needed.

Add a short comment above each entry explaining what it was and confirming it
was rotated, so the next person (or your future self) knows it's safe to
leave suppressed:

```
# Old AWS key exposed in commit a1b2c3d — rotated 2026-07-14, ticket SEC-123
a1b2c3d4e5f6...:infra/deploy.sh:aws-access-token:17
```

### Option B — Purge it from git history (thorough, disruptive)

Actually removes the secret from every commit, so it no longer exists
anywhere in the repo — not even in old commit history. Necessary if the repo
is public, might become public, or your compliance requirements demand it.

Use **`git filter-repo`** (the current recommended tool — `git filter-branch`
is deprecated, BFG Repo-Cleaner is another common option):

```bash
# Example: strip a specific file's history entirely
git filter-repo --path path/to/file.js --invert-paths

# Or strip a specific string wherever it appears
git filter-repo --replace-text <(echo 'THE_SECRET_VALUE==>REDACTED')
```

Then force-push the rewritten history:

```bash
git push --force
```

**Before you do this:**

- Every commit hash after the rewritten one changes. Everyone with a local
  clone needs to re-clone or hard-reset — a simple `git pull` will not work
  and can reintroduce the secret.
- You'll need to temporarily lift branch protection / force-push restrictions
  on the target branch, then re-enable them afterward.
- Coordinate the timing with your team before force-pushing a shared branch.

## Which option should you pick?

| Situation | Recommended |
|---|---|
| Private repo, small team, credential already rotated | Option A (suppress) |
| Public repo, or might become public | Option B (purge) |
| Compliance/audit requires the secret not exist in history at all | Option B (purge) |
| Long-lived repo with many contributors/forks, rewriting history is impractical | Option A (suppress) |

If in doubt, start with Option A (rotate + suppress) — it's fast, safe, and
non-disruptive. Escalate to Option B only if you have a specific reason the
secret can't remain in history at all.

## Related

- `.security/suppressions.yml` (used for Checkov/Trivy/Semgrep/etc. findings
  via `severity-gate.sh`) does **not** cover Gitleaks — Gitleaks has its own
  separate zero-secrets enforcement step. `.gitleaksignore` is the correct
  mechanism specifically for Gitleaks findings.
- [Gitleaks documentation](https://github.com/gitleaks/gitleaks) for more on
  fingerprints, `.gitleaksignore` syntax, and config options.
