#!/usr/bin/env python3
"""Push SARIF findings + a per-scanner scan summary to Azure Monitor Log
Analytics via the Logs Ingestion API, for the DevSecOps status Workbook.

Reads every *.sarif file in --sarif-dir (same directory summarize-sarif.py
reads) and POSTs two batches:
  - one row per finding                -> Custom-DevSecOpsFindings_CL
  - one row per scanner (this build)   -> Custom-DevSecOpsScans_CL

Auth: caller must obtain an AAD bearer token for the https://monitor.azure.com
resource (e.g. `az account get-access-token --resource https://monitor.azure.com`
under a workload-identity-federated ADO service connection — no secrets) and
pass it via --token or the AZURE_MONITOR_TOKEN env var.

Known limitation: a scanner only produces a Scans_CL row if its job got far
enough to write a SARIF file into --sarif-dir (see publish-sarif.yml). A job
that fails before that point (e.g. tool install failure) is invisible here —
it will show as "missing" in the Workbook's coverage tab, not as "failed".
DurationSeconds is not populated in v1 (would need the Build Timeline API).
"""
import argparse
import collections
import hashlib
import json
import os
import pathlib
import sys
import urllib.error
import urllib.request

LEVEL_MAP = {"error": "HIGH", "warning": "MEDIUM", "note": "LOW", "none": "INFO"}
BATCH_SIZE = 500
API_VERSION = "2023-01-01"


def severity_from(result, rule):
    # Mirrors severity-gate.sh / summarize-sarif.py. Kept as a third,
    # independent copy on purpose: severity-gate.sh's classifier lives in an
    # inline bash heredoc, summarize-sarif.py has no importable module
    # boundary. Consolidating into one shared module is a reasonable v1.2
    # follow-up, not done here to keep this change additive/low-risk.
    sec = (result.get("properties", {}) or {}).get("security-severity")
    if sec:
        try:
            score = float(sec)
            if score >= 9.0:
                return "CRITICAL"
            if score >= 7.0:
                return "HIGH"
            if score >= 4.0:
                return "MEDIUM"
            return "LOW"
        except ValueError:
            pass
    level = (result.get("level") or rule.get("defaultConfiguration", {}).get("level") or "warning").lower()
    return LEVEL_MAP.get(level, "MEDIUM")


def load_suppressions(path):
    suppressed_rules, suppressed_cves = set(), set()
    if not path or not os.path.isfile(path):
        return suppressed_rules, suppressed_cves
    try:
        import yaml
        with open(path) as f:
            data = yaml.safe_load(f) or {}
        for item in data.get("rules", []) or []:
            suppressed_rules.add((item.get("scanner", "*"), item.get("ruleId", "")))
        for item in data.get("cves", []) or []:
            suppressed_cves.add(item.get("id", ""))
    except ImportError:
        print("##[warning][emit-telemetry] PyYAML not installed; suppressions ignored", file=sys.stderr)
    except Exception as e:
        print(f"##[warning][emit-telemetry] suppressions file invalid: {e}", file=sys.stderr)
    return suppressed_rules, suppressed_cves


def fingerprint(repo, scanner, rule_id, file_path, start_line):
    raw = f"{repo}|{scanner}|{rule_id}|{file_path}|{start_line}"
    return hashlib.sha256(raw.encode()).hexdigest()[:16]


def build_rows(sarif_dir, ctx, suppressed_rules, suppressed_cves):
    findings, scans = [], []
    root = pathlib.Path(sarif_dir)
    if not root.is_dir():
        return findings, scans

    for sf in sorted(root.glob("*.sarif")):
        scanner = sf.stem
        counts = collections.Counter()
        try:
            data = json.loads(sf.read_text())
        except Exception as e:
            print(f"##[warning][emit-telemetry] {sf}: {e}", file=sys.stderr)
            scans.append({**ctx, "Scanner": scanner, "Status": "parse-error", **_zero_counts(), "DurationSeconds": 0.0})
            continue

        for run in data.get("runs", []):
            rules = {r.get("id"): r for r in run.get("tool", {}).get("driver", {}).get("rules", [])}
            for result in run.get("results", []):
                rule_id = result.get("ruleId", "")
                rule = rules.get(rule_id, {})
                sev = severity_from(result, rule)
                counts[sev] += 1

                suppressed = (scanner, rule_id) in suppressed_rules or ("*", rule_id) in suppressed_rules
                if not suppressed:
                    import re
                    cve_match = re.search(r"CVE-\d{4}-\d{4,7}", json.dumps(result))
                    if cve_match and cve_match.group(0) in suppressed_cves:
                        suppressed = True

                locations = result.get("locations", []) or [{}]
                phys = (locations[0].get("physicalLocation", {}) or {})
                file_path = (phys.get("artifactLocation", {}) or {}).get("uri", "")
                start_line = (phys.get("region", {}) or {}).get("startLine", 0)
                title = (result.get("message", {}) or {}).get("text", "")[:500]

                findings.append({
                    **ctx,
                    "Scanner": scanner,
                    "RuleId": rule_id,
                    "Severity": sev,
                    "Title": title,
                    "FilePath": file_path,
                    "StartLine": int(start_line or 0),
                    "Fingerprint": fingerprint(ctx["RepoName"], scanner, rule_id, file_path, start_line),
                    "Suppressed": suppressed,
                })

        scans.append({
            **ctx,
            "Scanner": scanner,
            "Status": "completed",
            "FindingsTotal": sum(counts.values()),
            "FindingsCritical": counts.get("CRITICAL", 0),
            "FindingsHigh": counts.get("HIGH", 0),
            "FindingsMedium": counts.get("MEDIUM", 0),
            "FindingsLow": counts.get("LOW", 0),
            "DurationSeconds": 0.0,
        })

    return findings, scans


def _zero_counts():
    return {"FindingsTotal": 0, "FindingsCritical": 0, "FindingsHigh": 0, "FindingsMedium": 0, "FindingsLow": 0}


def post_batch(endpoint, dcr_immutable_id, stream_name, token, rows):
    if not rows:
        return
    url = f"{endpoint.rstrip('/')}/dataCollectionRules/{dcr_immutable_id}/streams/{stream_name}?api-version={API_VERSION}"
    for i in range(0, len(rows), BATCH_SIZE):
        batch = rows[i:i + BATCH_SIZE]
        body = json.dumps(batch).encode("utf-8")
        req = urllib.request.Request(url, data=body, method="POST", headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        })
        try:
            with urllib.request.urlopen(req) as resp:
                resp.read()
        except urllib.error.HTTPError as e:
            print(f"##[warning][emit-telemetry] POST {stream_name} failed ({e.code}): {e.read().decode(errors='replace')}", file=sys.stderr)
        except urllib.error.URLError as e:
            print(f"##[warning][emit-telemetry] POST {stream_name} failed: {e}", file=sys.stderr)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--sarif-dir", required=True)
    p.add_argument("--suppressions", default="")
    p.add_argument("--endpoint", required=True, help="DCE logs ingestion endpoint")
    p.add_argument("--dcr-immutable-id", required=True)
    p.add_argument("--findings-stream", default="Custom-DevSecOpsFindings_CL")
    p.add_argument("--scans-stream", default="Custom-DevSecOpsScans_CL")
    p.add_argument("--token", default=os.environ.get("AZURE_MONITOR_TOKEN", ""))
    p.add_argument("--organization", default="")
    p.add_argument("--project", default="")
    p.add_argument("--repo", default="")
    p.add_argument("--branch", default="")
    p.add_argument("--build-id", default="")
    p.add_argument("--build-url", default="")
    p.add_argument("--stack", default="")
    p.add_argument("--tier", default="")
    p.add_argument("--commit", default="")
    p.add_argument("--build-reason", default="")
    args = p.parse_args()

    if not args.token:
        print("##[warning][emit-telemetry] no token provided; skipping telemetry emission", file=sys.stderr)
        return 0

    ctx = {
        "TimeGenerated": None,  # let Azure Monitor stamp ingestion time; omit key entirely below
        "Organization": args.organization,
        "ProjectName": args.project,
        "RepoName": args.repo,
        "Branch": args.branch,
        "BuildId": args.build_id,
        "BuildUrl": args.build_url,
        "Stack": args.stack,
        "Tier": args.tier,
        "Commit": args.commit,
        "BuildReason": args.build_reason,
    }
    ctx = {k: v for k, v in ctx.items() if v is not None}

    suppressed_rules, suppressed_cves = load_suppressions(args.suppressions)
    findings, scans = build_rows(args.sarif_dir, ctx, suppressed_rules, suppressed_cves)

    print(f"[emit-telemetry] {len(findings)} finding row(s), {len(scans)} scan row(s)")
    post_batch(args.endpoint, args.dcr_immutable_id, args.findings_stream, args.token, findings)
    post_batch(args.endpoint, args.dcr_immutable_id, args.scans_stream, args.token, scans)
    return 0


if __name__ == "__main__":
    sys.exit(main())
