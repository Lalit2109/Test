#!/usr/bin/env bash
# severity-gate.sh
# Parses a SARIF file, applies suppressions, and exits non-zero if any
# unsuppressed finding meets the fail threshold.
#
# Usage:
#   severity-gate.sh \
#     --scanner <name> --sarif <path> \
#     --fail-level HIGH|CRITICAL \
#     [--fail-on-fixed-only true|false] \
#     [--warn-only true|false] \
#     [--suppressions <path>]

set -euo pipefail

SCANNER=""
SARIF=""
FAIL_LEVEL="HIGH"
FAIL_ON_FIXED_ONLY="true"
WARN_ONLY="false"
SUPPRESSIONS=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --scanner) SCANNER="$2"; shift 2 ;;
    --sarif) SARIF="$2"; shift 2 ;;
    --fail-level) FAIL_LEVEL="$2"; shift 2 ;;
    --fail-on-fixed-only) FAIL_ON_FIXED_ONLY="$2"; shift 2 ;;
    --warn-only) WARN_ONLY="$2"; shift 2 ;;
    --suppressions) SUPPRESSIONS="$2"; shift 2 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

if [[ ! -f "$SARIF" ]]; then
  echo "##[warning][$SCANNER] SARIF not found at $SARIF; treating as no findings."
  exit 0
fi

command -v python3 >/dev/null || { echo "python3 required" >&2; exit 2; }

python3 - "$SARIF" "$SCANNER" "$FAIL_LEVEL" "$FAIL_ON_FIXED_ONLY" "$WARN_ONLY" "${SUPPRESSIONS:-}" <<'PY'
import json, os, re, sys, pathlib

sarif_path, scanner, fail_level, fail_on_fixed_only, warn_only, suppressions_path = sys.argv[1:7]
fail_levels = {"CRITICAL": 4, "HIGH": 3, "MEDIUM": 2, "LOW": 1, "NONE": 0}
threshold = fail_levels.get(fail_level.upper(), 3)
warn_only = warn_only.lower() == "true"
fail_on_fixed_only = fail_on_fixed_only.lower() == "true"

suppressed_rules = set()
suppressed_cves = set()
if suppressions_path and os.path.isfile(suppressions_path):
    try:
        import yaml
        with open(suppressions_path) as f:
            data = yaml.safe_load(f) or {}
        for item in data.get("rules", []) or []:
            suppressed_rules.add((item.get("scanner", "*"), item.get("ruleId", "")))
        for item in data.get("cves", []) or []:
            suppressed_cves.add(item.get("id", ""))
        print(f"[severity-gate][{scanner}] Loaded {len(suppressed_rules)} rule + {len(suppressed_cves)} CVE suppressions")
    except ImportError:
        print(f"##[warning][{scanner}] PyYAML not installed; suppressions ignored")
    except Exception as e:
        print(f"##[warning][{scanner}] suppressions file invalid: {e}")

def severity_from(result, rule):
    sev = (result.get("properties", {}) or {}).get("security-severity")
    if sev:
        try:
            score = float(sev)
            if score >= 9.0: return 4
            if score >= 7.0: return 3
            if score >= 4.0: return 2
            return 1
        except ValueError:
            pass
    level = (result.get("level") or rule.get("defaultConfiguration", {}).get("level") or "warning").lower()
    return {"error": 3, "warning": 2, "note": 1, "none": 0}.get(level, 2)

def has_fix(result):
    msg = json.dumps(result).lower()
    return "fixedversion" in msg or "fixed_version" in msg or '"fix":' in msg

with open(sarif_path) as f:
    sarif = json.load(f)

total = 0
blocking = 0
samples = []
for run in sarif.get("runs", []):
    rules = {r.get("id"): r for r in run.get("tool", {}).get("driver", {}).get("rules", [])}
    for result in run.get("results", []):
        rule_id = result.get("ruleId", "")
        rule = rules.get(rule_id, {})
        sev = severity_from(result, rule)
        total += 1
        if (scanner, rule_id) in suppressed_rules or ("*", rule_id) in suppressed_rules:
            continue
        cve_match = re.search(r"CVE-\d{4}-\d{4,7}", json.dumps(result))
        if cve_match and cve_match.group(0) in suppressed_cves:
            continue
        if sev < threshold:
            continue
        if fail_on_fixed_only and scanner in ("trivy-fs", "trivy-image", "dependency-check"):
            if not has_fix(result):
                continue
        blocking += 1
        if len(samples) < 5:
            msg = (result.get("message", {}) or {}).get("text", "")[:160]
            samples.append(f"  - [{sev}] {rule_id}: {msg}")

print(f"[severity-gate][{scanner}] total={total} blocking={blocking} threshold={fail_level} fixed_only={fail_on_fixed_only}")
for s in samples:
    print(s)

if blocking > 0:
    print(f"##vso[task.logissue type=error][{scanner}] {blocking} blocking finding(s) at >= {fail_level}")
    if warn_only:
        print(f"##[warning][{scanner}] warnOnly=true; not failing.")
        sys.exit(0)
    sys.exit(1)
sys.exit(0)
PY
