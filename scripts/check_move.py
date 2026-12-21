#!/usr/bin/env python3
"""Prove a move increment left the tests unchanged.

Usage:
  python3 scripts/check_move.py <base-ref> [--map docs/rename-map.tsv]

Compares every test file changed between <base-ref> and HEAD. For a moved or
modified test file, the old content with the rename map applied must equal
the new content exactly. Added or deleted test files fail the check, because
a move never adds or removes tests. Commit the move before running this.

Exit status 0 means the tests are unchanged apart from module names.
"""
import argparse
import difflib
import re
import subprocess
import sys


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True,
                          text=True, errors="surrogateescape").stdout


def is_test(path):
    return ("/test/" in "/" + path or path.endswith("_SUITE.erl")
            or path.endswith("_tests.erl") or path.endswith("_test.exs"))


def load_map(path):
    mapping = {}
    try:
        with open(path, encoding="utf-8") as source:
            for line in source:
                parts = line.rstrip("\n").split("\t")
                if len(parts) >= 2 and parts[0]:
                    mapping[parts[0]] = parts[1]
    except FileNotFoundError:
        pass
    return mapping


def apply_map(text, mapping):
    if not mapping:
        return text
    names = sorted((re.escape(n) for n in mapping), key=len, reverse=True)
    pattern = re.compile(r"(?<![A-Za-z0-9_@])(" + "|".join(names) + r")(?![A-Za-z0-9_@])")
    return pattern.sub(lambda m: mapping[m.group(1)], text)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("base")
    parser.add_argument("--map", default="docs/rename-map.tsv")
    args = parser.parse_args()

    mapping = load_map(args.map)
    status = git("diff", "-M50%", "--name-status", args.base, "HEAD")
    pairs, added, deleted = [], set(), set()
    for line in status.splitlines():
        fields = line.split("\t")
        code = fields[0]
        if code.startswith("R"):
            pairs.append((fields[1], fields[2]))
        elif code in ("M", "T"):
            pairs.append((fields[1], fields[1]))
        elif code == "A":
            added.add(fields[1])
        elif code == "D":
            deleted.add(fields[1])
    # Git misses renames of small files; pair them through the rename map.
    for old in sorted(deleted):
        new = apply_map(old, mapping)
        if new in added:
            pairs.append((old, new))
            added.discard(new)
            deleted.discard(old)

    failures, checked = [], 0
    for path in sorted(added | deleted):
        if is_test(path):
            kind = "added" if path in added else "deleted"
            failures.append(f"{path}: test file {kind}; a move must not add or remove tests")
    for old, new in pairs:
        if not (is_test(old) or is_test(new)):
            continue
        checked += 1
        before = apply_map(git("show", f"{args.base}:{old}"), mapping)
        after = git("show", f"HEAD:{new}")
        if before != after:
            diff = difflib.unified_diff(before.splitlines(), after.splitlines(),
                                        f"{args.base}:{old} (renamed)", f"HEAD:{new}",
                                        lineterm="", n=1)
            failures.append(f"{new}: content differs beyond module names\n" + "\n".join(list(diff)[:40]))

    print(f"Checked {checked} test files against {args.base} with {len(mapping)} renames.")
    if failures:
        print("\nNOT a pure move:")
        for failure in failures:
            print("- " + failure)
        sys.exit(1)
    print("Tests unchanged apart from module names.")


if __name__ == "__main__":
    main()
