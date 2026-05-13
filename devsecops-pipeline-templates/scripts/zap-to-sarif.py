#!/usr/bin/env python3
"""Convert OWASP ZAP JSON report to a minimal SARIF v2.1.0 document."""
import json, sys, pathlib

ZAP_RISK_TO_LEVEL = {"3": "error", "2": "warning", "1": "note", "0": "none"}
ZAP_RISK_TO_SCORE = {"3": "8.5", "2": "5.5", "1": "3.0", "0": "0.0"}

def main(src, dst):
    src_p = pathlib.Path(src)
    if not src_p.exists():
        pathlib.Path(dst).write_text(json.dumps({"version":"2.1.0","runs":[]}))
        return
    data = json.loads(src_p.read_text())
    rules, results = {}, []
    for site in data.get("site", []):
        for alert in site.get("alerts", []):
            rid = str(alert.get("pluginid") or alert.get("alertRef") or alert.get("alert"))
            if rid not in rules:
                rules[rid] = {
                    "id": rid,
                    "name": alert.get("alert", rid),
                    "shortDescription": {"text": alert.get("alert", "")},
                    "fullDescription": {"text": alert.get("desc", "")[:1000]},
                    "helpUri": alert.get("reference", "").split("\n")[0] if alert.get("reference") else "",
                }
            risk = str(alert.get("riskcode", "1"))
            for inst in alert.get("instances", []) or [{}]:
                results.append({
                    "ruleId": rid,
                    "level": ZAP_RISK_TO_LEVEL.get(risk, "warning"),
                    "message": {"text": f"{alert.get('alert','')}: {inst.get('uri','')}"},
                    "properties": {"security-severity": ZAP_RISK_TO_SCORE.get(risk, "3.0")},
                    "locations": [{
                        "physicalLocation": {
                            "artifactLocation": {"uri": inst.get("uri","")}
                        }
                    }]
                })
    sarif = {
        "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
        "version": "2.1.0",
        "runs": [{
            "tool": {"driver": {"name": "OWASP-ZAP", "rules": list(rules.values())}},
            "results": results
        }]
    }
    pathlib.Path(dst).write_text(json.dumps(sarif, indent=2))

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
