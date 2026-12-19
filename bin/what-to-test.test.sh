#!/bin/sh
# what-to-test.sh against a throwaway repo.
set -e
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "what-to-test.test: $*" >&2; exit 1; }
cd "$tmp"
git init -q && git config user.email t@t && git config user.name t && git config commit.gpgsign false && git config tag.gpgsign false
c() { git commit -q --allow-empty -m "$1"; }
c "Old work"; git tag v1.0.0; c "First change"; c "Second change"
first=$(git rev-parse HEAD~1)

# Commits since the last v* tag, newest first, as a list.
out=$("$here/what-to-test.sh")
[ "$out" = "- Second change
- First change" ] || fail "since tag: got $out"

# A push range gives only that push's commits.
out=$("$here/what-to-test.sh" "$first")
[ "$out" = "- Second change" ] || fail "range: got $out"

# A new branch (all-zero before) falls back to the tag.
out=$("$here/what-to-test.sh" 0000000000000000000000000000000000000000)
[ "$(echo "$out" | wc -l | tr -d ' ')" = 2 ] || fail "zeros: got $out"

# Cut to the limit on a line boundary.
i=0; while [ $i -lt 300 ]; do c "Change number $i with some words"; i=$((i+1)); done
out=$("$here/what-to-test.sh")
[ "$(printf %s "$out" | wc -c | tr -d ' ')" -le 4000 ] || fail "over the limit"
echo "$out" | tail -1 | grep -q '^- Change number [0-9]* with some words$' || fail "cut mid-line"
out=$(WHAT_TO_TEST_LIMIT=40 "$here/what-to-test.sh")
[ "$out" = "- Change number 299 with some words" ] || fail "small limit: got $out"

echo "what-to-test: ok"
