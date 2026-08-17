#!/usr/bin/env python3
"""
Turn a SqlPackage deploy report into a reviewable summary, and gate on it.

A deploy report is the answer to the question a manual-deployment team asks every
release: "what is this actually going to do to the database?" SqlPackage answers
it in XML, which nobody reads. This renders it as Markdown, publishes it to the
Azure DevOps build summary, and fails the build when the plan includes an
operation that can destroy data.

Usage
-----
    analyze-deploy-report.py REPORT.xml [options]

      --title TEXT           heading for the summary        (default: Deployment plan)
      --markdown-out PATH    write the Markdown summary here
      --fail-on-data-loss    exit 2 if the plan has data-loss alerts
      --fail-on-change       exit 3 if the plan has ANY operation (drift checks)
      --azdo                 emit Azure DevOps logging commands

Exit codes
----------
      0  reviewed, nothing that violates the chosen gates
      2  data-loss alerts present and --fail-on-data-loss was set
      3  changes present and --fail-on-change was set
      4  the report could not be read

Note that 0 does NOT mean "no changes" - it means "no gate was violated".
Check the summary for what is actually being deployed.
"""

from __future__ import annotations

import argparse
import sys
import xml.etree.ElementTree as ET
from collections import defaultdict
from pathlib import Path

# Operations that can lose data or take a table offline. These drive the
# highlighting in the summary; the hard gate is the DataIssue alert list, which
# is DacFx's own assessment.
DESTRUCTIVE_OPERATIONS = {"Drop", "TableRebuild"}


def strip_ns(tag: str) -> str:
    """Return the local name of an XML tag, discarding any namespace."""
    return tag.rsplit("}", 1)[-1]


def find_all(root: ET.Element, name: str) -> list[ET.Element]:
    """Find elements by local name, so the report namespace can change without
    breaking this script (it has changed between DacFx versions before)."""
    return [el for el in root.iter() if strip_ns(el.tag) == name]


def parse_report(path: Path):
    root = ET.parse(path).getroot()

    issues: list[str] = []
    for alert in find_all(root, "Alert"):
        alert_name = alert.get("Name", "Unknown")
        for issue in alert:
            if strip_ns(issue.tag) != "Issue":
                continue
            value = (issue.get("Value") or "").strip()
            if value:
                issues.append(f"{alert_name}: {value}")

    operations: dict[str, list[tuple[str, str]]] = defaultdict(list)
    for operation in find_all(root, "Operation"):
        op_name = operation.get("Name", "Unknown")
        for item in operation:
            if strip_ns(item.tag) != "Item":
                continue
            operations[op_name].append(
                (item.get("Value", "?"), item.get("Type", "?"))
            )

    return issues, operations


def render_markdown(title: str, issues, operations) -> str:
    total = sum(len(v) for v in operations.values())
    lines = [f"## {title}", ""]

    if total == 0 and not issues:
        lines += [
            "**No changes.** The target database already matches the model.",
            "",
        ]
        return "\n".join(lines)

    # Headline counts first - this is the line a reviewer reads.
    counts = ", ".join(
        f"{name} {len(items)}" for name, items in sorted(operations.items())
    )
    lines += [f"**{total} operation(s):** {counts or 'none'}", ""]

    if issues:
        lines += [
            f"### :warning: {len(issues)} data-loss warning(s)",
            "",
            "The deployment plan includes changes DacFx believes can destroy data.",
            "Do not approve this release until each line below is understood and",
            "intended. See `docs/05-safe-schema-changes.md` for the safe rewrite of",
            "each common case.",
            "",
        ]
        for issue in issues:
            lines.append(f"- {issue}")
        lines.append("")

    for name in sorted(operations):
        items = operations[name]
        marker = " :rotating_light:" if name in DESTRUCTIVE_OPERATIONS else ""
        lines += [f"### {name} ({len(items)}){marker}", ""]
        for value, obj_type in sorted(items):
            lines.append(f"- `{value}` — {obj_type}")
        lines.append("")

    return "\n".join(lines)


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--title", default="Deployment plan")
    parser.add_argument("--markdown-out", type=Path)
    parser.add_argument("--fail-on-data-loss", action="store_true")
    parser.add_argument("--fail-on-change", action="store_true")
    parser.add_argument("--azdo", action="store_true")
    args = parser.parse_args(argv)

    if not args.report.is_file():
        print(f"ERROR: deploy report not found: {args.report}", file=sys.stderr)
        return 4

    try:
        issues, operations = parse_report(args.report)
    except ET.ParseError as exc:
        print(f"ERROR: could not parse {args.report}: {exc}", file=sys.stderr)
        return 4

    markdown = render_markdown(args.title, issues, operations)
    print(markdown)

    if args.markdown_out:
        args.markdown_out.parent.mkdir(parents=True, exist_ok=True)
        args.markdown_out.write_text(markdown, encoding="utf-8")
        if args.azdo:
            # Renders the Markdown in the Azure DevOps build summary tab, so the
            # plan is visible without downloading an artifact.
            print(f"##vso[task.uploadsummary]{args.markdown_out.resolve()}")

    total = sum(len(v) for v in operations.values())

    if args.azdo:
        for issue in issues:
            print(f"##vso[task.logissue type=warning]{issue}")
        print(f"##vso[task.setvariable variable=DeployOperationCount]{total}")
        print(f"##vso[task.setvariable variable=DeployDataLossCount]{len(issues)}")

    if issues and args.fail_on_data_loss:
        print(
            f"\nFAILED: {len(issues)} data-loss warning(s) and --fail-on-data-loss "
            f"is set.\nIf the change is intended, see docs/05-safe-schema-changes.md "
            f"for how to authorise it.",
            file=sys.stderr,
        )
        return 2

    if total and args.fail_on_change:
        print(
            f"\nFAILED: {total} pending operation(s) and --fail-on-change is set.\n"
            f"The target has drifted from the model, or a release is unshipped.",
            file=sys.stderr,
        )
        return 3

    return 0


if __name__ == "__main__":
    sys.exit(main())
