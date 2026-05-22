#!/usr/bin/env python3
"""Convert pipeline-flow-business-guide.md to Word, replacing Mermaid with readable flow text."""
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SRC = REPO / "docs" / "pipeline-flow-business-guide.md"
OUT = REPO / "docs" / "pipeline-flow-business-guide.docx"

FIGURE_TEXT = {
    "flowchart LR\n  subgraph consumer": (
        "**Figure 1 — Two repositories**\n\n"
        "Your project repository contains: application/Terraform code, a short azure-pipelines.yml, "
        "and optional suppressions file.\n\n"
        "The platform repository (shared) contains: pipeline templates, gate scripts, and org policies.\n\n"
        "Flow: Your pipeline entry points to the platform templates (pinned version). "
        "Each run checks out both repos on the build agent — your code for scanning, platform files for rules and reporting."
    ),
    "sequenceDiagram": (
        "**Figure 2 — How a pipeline run starts**\n\n"
        "1. Developer pushes code or opens a pull request.\n"
        "2. Azure DevOps loads platform templates (pinned tag, e.g. v1).\n"
        "3. Build agent checks out your repository.\n"
        "4. Build agent checks out the platform repository (scripts and policies).\n"
        "5. Security scanner jobs run in parallel.\n"
        "6. Results are aggregated and published (summary + Defender)."
    ),
    'START["Pipeline triggered"]': (
        "**Figure 3 — Fast vs full decision**\n\n"
        "Pipeline triggered → Is this a PR or protected branch (main/develop/release)?\n"
        "• **No** (feature branch push) → Fast scans only → Aggregate reports.\n"
        "• **Yes** → Fast + full scans → Aggregate reports → May continue to plan/deploy/DAST."
    ),
    'subgraph S1["Stage 1 — SecurityScan"]': (
        "**Figure 4 — Terraform pipeline stages**\n\n"
        "**Stage 1 — SecurityScan** (parallel): Gitleaks → Aggregate; Checkov fast → Aggregate; "
        "Checkov full (PR/main only) → Aggregate; tfsec (PR/main only) → Aggregate. "
        "Aggregate builds summary and sends to Defender.\n\n"
        "**Stage 2 — TerraformPlan** (full mode only): init, fmt, validate, plan.\n\n"
        "**Stage 3 — TerraformApply** (main branch only): apply approved plan to environment."
    ),
    'subgraph SEC["Stage 1 — SecurityScan"]': (
        "**Figure 5 — Application pipeline stages (.NET example)**\n\n"
        "**Stage 1 — SecurityScan**: Parallel scanners (Gitleaks, Semgrep, Checkov, etc.) "
        "plus full-only tools (Sonar, Trivy, OWASP DC) → Aggregate reports.\n\n"
        "**Stage 2 — Container** (if Docker configured): Build image → Scan image → SBOM + sign.\n\n"
        "**Stage 3 — Deploy** (main + full): Deploy to environment.\n\n"
        "**Stage 4 — DAST** (optional URL): OWASP ZAP baseline scan."
    ),
    'A["Checkout your code"]': (
        "**Figure 6 — Inside one scanner job**\n\n"
        "Checkout your code → Checkout platform scripts → Install scanner → "
        "Run scan (SARIF output) → Severity gate (pass/fail) → Publish artifact."
    ),
    'SARIF1["gitleaks.sarif"]': (
        "**Figure 7 — Aggregate evidence**\n\n"
        "Scanner outputs (gitleaks.sarif, checkov.sarif, tfsec.sarif, etc.) → **Aggregate job** →\n"
        "• security-summary.md (human-readable)\n"
        "• msdo.sarif → Microsoft Defender for DevOps\n"
        "• security-bundle artifact (audit)"
    ),
}


def replace_mermaid(text: str) -> str:
    def replacer(match):
        body = match.group(1)
        for key, desc in FIGURE_TEXT.items():
            if key in body:
                return desc + "\n\n"
        return "_[Diagram — see markdown source for visual version]_\n\n"

    return re.sub(r"```mermaid\n(.*?)```", replacer, text, flags=re.DOTALL)


def main():
    md = SRC.read_text(encoding="utf-8")
    md = replace_mermaid(md)
    md = md.replace("---\n", "\n")  # pandoc horizontal rules optional
    tmp = REPO / "docs" / ".pipeline-flow-business-guide-word.md"
    tmp.write_text(md, encoding="utf-8")
    cmd = [
        "pandoc",
        str(tmp),
        "-o",
        str(OUT),
        "--from=markdown",
        "--to=docx",
        "--metadata",
        "title=DevSecOps Pipeline — Business Guide",
        "--metadata",
        "author=Platform DevSecOps",
    ]
    subprocess.run(cmd, check=True)
    tmp.unlink(missing_ok=True)
    print(f"Wrote {OUT}")


if __name__ == "__main__":
    main()
