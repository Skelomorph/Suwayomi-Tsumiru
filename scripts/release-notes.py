#!/usr/bin/env python3
"""Print only the changelog section for a release tag.

Usage: python3 scripts/release-notes.py <tag> [--changelog PATH]

Matches a `## ...` section whose heading contains the tag (with an optional
leading `v`) as a whole version token. Exits non-zero if no section matches.
"""
import argparse
import re
import sys


def extract(lines, tag):
    needle = tag.strip().lstrip("v")
    pat = re.compile(r"(?<![0-9A-Za-z.-])v?" + re.escape(needle) + r"(?![0-9A-Za-z.-])")
    sections = []
    current = None
    for line in lines:
        if line.startswith("## "):
            if current is not None:
                sections.append(current)
            current = [line]
        elif current is not None:
            current.append(line)
    if current is not None:
        sections.append(current)
    for section in sections:
        if pat.search(section[0]):
            body = "".join(section[1:]).strip()
            return body
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("tag")
    ap.add_argument("--changelog", default="CHANGELOG-mod.md")
    args = ap.parse_args()
    with open(args.changelog, "r", encoding="utf-8-sig") as f:
        lines = f.read().splitlines(keepends=True)
    body = extract(lines, args.tag)
    if body is None:
        print(f"No changelog section found for tag {args.tag}", file=sys.stderr)
        return 1
    sys.stdout.write(body.rstrip() + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
