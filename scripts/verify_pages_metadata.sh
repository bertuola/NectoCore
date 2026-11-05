#!/usr/bin/env bash
set -euo pipefail

if (($# < 2 || $# > 3)); then
  echo "usage: verify_pages_metadata.sh <metadata-file> <expected-revision> [coverage-summary]" >&2
  exit 2
fi

metadata=$1
expected_revision=$2
expected_coverage=${3-}

if [[ ! -s "$metadata" ]]; then
  echo "Pages metadata is missing or empty: $metadata" >&2
  exit 1
fi

if [[ ! "$expected_revision" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Expected revision is not a full Git commit SHA." >&2
  exit 1
fi

coverage_pattern='^Combined handwritten core coverage: [0-9]+\.[0-9]{2}% \([0-9]+/[0-9]+ executable lines\)$'
if [[ -n "$expected_coverage" && ! "$expected_coverage" =~ $coverage_pattern ]]; then
  echo "Coverage summary has an invalid format." >&2
  exit 1
fi

mapfile -t metadata_lines < "$metadata"
if ((${#metadata_lines[@]} != 2)) ||
  [[ "${metadata_lines[0]}" != "revision=$expected_revision" ]] ||
  [[ ! "${metadata_lines[1]}" =~ ^coverage=(.*)$ ]]; then
  echo "Pages metadata does not match the expected revision and coverage summary." >&2
  exit 1
fi

actual_coverage=${BASH_REMATCH[1]}
if [[ ! "$actual_coverage" =~ $coverage_pattern ]] ||
  [[ -n "$expected_coverage" && "$actual_coverage" != "$expected_coverage" ]]; then
  echo "Pages metadata does not match the expected revision and coverage summary." >&2
  exit 1
fi
