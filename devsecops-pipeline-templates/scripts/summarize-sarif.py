#!/usr/bin/env python3
"""Aggregate SARIF files in a directory into a markdown summary."""
import json, sys, pathlib, collections

LEVEL_MAP = {"error": "HIGH", "warning": "MEDIUM", "note": "LOW", "none": "INFO"}

def severity(result, rule):
    sec = (result.get("properties", {}) or {}).get("security-severity")
    if sec:
        try:
            s = float(sec)
            if s >= 9.0: return "CRITICAL"
            if s >= 7.0: return "HIGH"
            if s >= 4.0: return "MEDIUM"
            return "LOW"
        except ValueError:
            pass
    lvl = (result.get("level") or rule.get("defaultConfiguration", {}).get("level") or "warning").lower()
    return LEVEL_MAP.get(lvl, "MEDIUM")

def main(sarif_dir):
    root = pathlib.Path(sarif_dir)
    if not root.is_dir():
        print(f"# Security summary\n\nNo SARIF directory at {sarif_dir}")
        return
    per_scanner = collections.OrderedDict()
    grand_total = collections.Counter()
    for sf in sorted(root.glob("*.sarif")):
        scanner = sf.stem
        counts = collections.Counter()
        try:
            data = json.loads(sf.read_text())
        except Exception as e:
            per_scanner[scanner] = {"error": str(e)}
            continue
        for run in data.get("runs", []):
            rules = {r.get("id"): r for r in run.get("tool", {}).get("driver", {}).get("rules", [])}
            for result in run.get("results", []):
                sev = severity(result, rules.get(result.get("ruleId", ""), {}))
                counts[sev] += 1
                grand_total[sev] += 1
        per_scanner[scanner] = counts

    print("# Security scan summary\n")
    print("| Scanner | CRITICAL | HIGH | MEDIUM | LOW |")
    print("|---|---:|---:|---:|---:|")
    for scanner, counts in per_scanner.items():
        if isinstance(counts, dict) and "error" in counts:
            print(f"| {scanner} | err | err | err | err |")
            continue
        print(f"| {scanner} | {counts.get('CRITICAL',0)} | {counts.get('HIGH',0)} | {counts.get('MEDIUM',0)} | {counts.get('LOW',0)} |")
    print(f"| **TOTAL** | **{grand_total['CRITICAL']}** | **{grand_total['HIGH']}** | **{grand_total['MEDIUM']}** | **{grand_total['LOW']}** |")

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
