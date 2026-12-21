#!/usr/bin/env python3
"""Rename Erlang modules by prefix for a move increment.

Example (dry run first, then for real):
  python3 scripts/rename_modules.py --from opendsc_ --to necto_ \
      --paths apps/core/necto_core/src apps/core/necto_core/test --dry-run
  python3 scripts/rename_modules.py --from opendsc_ --to necto_ \
      --paths apps/core/necto_core/src apps/core/necto_core/test

What it does:
  * Finds every .erl/.hrl file under --paths whose name starts with --from.
  * Renames those files with `git mv` and replaces the module names as whole
    words in source files across the repository (Erlang, Elixir, rebar and
    sys.config files).
  * Leaves double-quoted strings and binaries alone, and lists each such
    occurrence for review: event names, metric names, unit names and other
    operator- or peer-visible names must not change in a move.
  * Appends the old -> new pairs to docs/rename-map.tsv, which
    scripts/check_move.py uses to prove the tests are unchanged.

Review the warnings and the diff before committing.
"""
import argparse
import pathlib
import re
import subprocess
import sys

SOURCE_GLOBS = ["*.erl", "*.hrl", "*.app.src", "*.escript", "*.ex", "*.exs",
                "rebar.config", "rebar.config.script", "*.config"]
SKIP_DIRS = {".git", "_build", "deps", "node_modules", "_checkouts"}
STRING_RE = re.compile(r'"(?:\\.|[^"\\])*"')


def repo_root() -> pathlib.Path:
    out = subprocess.run(["git", "rev-parse", "--show-toplevel"],
                         check=True, capture_output=True, text=True)
    return pathlib.Path(out.stdout.strip())


def source_files(root: pathlib.Path):
    seen = set()
    for pattern in SOURCE_GLOBS:
        for path in root.rglob(pattern):
            if any(part in SKIP_DIRS for part in path.parts):
                continue
            if path.is_file() and path not in seen:
                seen.add(path)
                yield path


def word_re(names):
    alternatives = "|".join(sorted((re.escape(n) for n in names), key=len, reverse=True))
    return re.compile(r"(?<![A-Za-z0-9_@])(" + alternatives + r")(?![A-Za-z0-9_@])")


def replace_outside_strings(line, pattern, mapping):
    """Replace names outside double-quoted strings; return new line and hits in strings."""
    pieces, hits, last = [], [], 0
    for match in STRING_RE.finditer(line):
        pieces.append(pattern.sub(lambda m: mapping[m.group(1)], line[last:match.start()]))
        literal = match.group(0)
        hits.extend(m.group(1) for m in pattern.finditer(literal))
        pieces.append(literal)
        last = match.end()
    pieces.append(pattern.sub(lambda m: mapping[m.group(1)], line[last:]))
    return "".join(pieces), hits


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--from", dest="old", required=True, help="old prefix, e.g. opendsc_")
    parser.add_argument("--to", dest="new", required=True, help="new prefix, e.g. necto_")
    parser.add_argument("--paths", nargs="+", required=True, help="directories whose modules move")
    parser.add_argument("--map", default="docs/rename-map.tsv")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    root = repo_root()
    mapping = {}
    files_to_move = []
    for base in args.paths:
        for path in (root / base).rglob("*"):
            if path.suffix in (".erl", ".hrl") and path.stem.startswith(args.old):
                new_stem = args.new + path.stem[len(args.old):]
                if path.suffix == ".erl":
                    mapping[path.stem] = new_stem
                files_to_move.append((path, path.with_name(new_stem + path.suffix)))
    if not mapping:
        sys.exit("No modules with prefix %r under %s" % (args.old, args.paths))

    pattern = word_re(mapping)
    changed, warnings = [], []
    for path in source_files(root):
        text = path.read_text(encoding="utf-8", errors="surrogateescape")
        new_lines = []
        for number, line in enumerate(text.splitlines(keepends=True), 1):
            new_line, hits = replace_outside_strings(line, pattern, mapping)
            for hit in hits:
                warnings.append(f"{path.relative_to(root)}:{number}: '{hit}' inside a string (left unchanged)")
            new_lines.append(new_line)
        new_text = "".join(new_lines)
        if new_text != text:
            changed.append(path)
            if not args.dry_run:
                path.write_text(new_text, encoding="utf-8", errors="surrogateescape")

    print(f"{len(mapping)} modules, {len(files_to_move)} files to rename, "
          f"{len(changed)} files with references updated")
    for old, new in sorted(mapping.items()):
        print(f"  {old} -> {new}")
    if warnings:
        print("\nReview these occurrences inside strings (not renamed):")
        for warning in warnings:
            print("  " + warning)

    if args.dry_run:
        print("\nDry run: nothing changed.")
        return

    for src, dst in files_to_move:
        subprocess.run(["git", "mv", str(src), str(dst)], check=True, cwd=root)

    map_path = root / args.map
    map_path.parent.mkdir(parents=True, exist_ok=True)
    existing = set()
    if map_path.exists():
        existing = {tuple(l.split("\t")[:2]) for l in map_path.read_text().splitlines() if "\t" in l}
    with map_path.open("a", encoding="utf-8") as out:
        for pair in sorted(mapping.items()):
            if pair not in existing:
                out.write(f"{pair[0]}\t{pair[1]}\n")
    print(f"\nRename map updated: {args.map}")


if __name__ == "__main__":
    main()
