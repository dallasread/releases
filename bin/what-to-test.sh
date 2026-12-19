#!/bin/sh
# Prints the TestFlight What to Test text: one "- subject" line per commit, newest first.
# Usage: what-to-test.sh [before-sha]
# With a before sha, the commits in before..HEAD (one push). Without one, or with the all-zero sha
# of a new branch, the commits since the last v* tag. Cut on a line to WHAT_TO_TEST_LIMIT (4000).
set -e
limit=${WHAT_TO_TEST_LIMIT:-4000}
before=$1
case $before in ''|*[!0]*) ;; *) before= ;; esac
[ -n "$before" ] || before=$(git describe --tags --abbrev=0 --match 'v*' HEAD~1 2>/dev/null || true)
range=${before:+$before..}HEAD
git log --no-merges --format='- %s' "$range" | awk -v limit="$limit" '
  { n = length($0) + (out == "" ? 0 : 1); if (total + n > limit) exit; out = out (out == "" ? "" : "\n") $0; total += n }
  END { if (out != "") print out }'
