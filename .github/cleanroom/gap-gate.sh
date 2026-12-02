#!/usr/bin/env bash
# cleanroom-ai gap gate.
#
# Usage: gap-gate.sh <head-ref>
#
# Reads git objects only. Nothing from the pull request is checked out or run.
#
# Marker: GAP- followed by digits, as a whole word, in any tracked file of the
# head tree outside specs/.
# specs/GAPS.md entries:
#     ## GAP-<nn>
#     Status: open | resolved
#     Question: <the question>
#     Spec: <requirement id>        (resolved entries only)
#
# Fails when a marker exists outside specs/, an entry is open, a resolved entry
# names a requirement id that does not occur in specs/, or GAPS.md is malformed.
# The gate checks that an answer is referenced, not that it is right.
set -euo pipefail
export LC_ALL=C

die() { printf 'gap-gate: %s\n' "$*" >&2; exit 2; }

[ "$#" -eq 1 ] || die "usage: gap-gate.sh <head-ref>"
head_ref=$1

cd "$(git rev-parse --show-toplevel)"
git rev-parse --verify --quiet "${head_ref}^{commit}" >/dev/null || die "cannot resolve head ref"
head_sha=$(git rev-parse "${head_ref}^{commit}")

fail=0
problem() {
  local s=$1
  s=${s//'%'/%25}; s=${s//$'\r'/%0D}; s=${s//$'\n'/%0A}
  printf 'finding: %s\n' "$1"
  printf '::error title=cleanroom gap::%s\n' "$s"
  fail=1
}

printf 'gap-gate: head %s\n' "$head_sha"

# 1. Markers outside specs/.
set +e
markers=$(git -c core.quotePath=false grep --text -n -w -E -o 'GAP-[0-9]+' "$head_sha" -- . ':(exclude)specs/')
rc=$?
set -e
[ "$rc" -le 1 ] || die "git grep failed"
if [ -n "$markers" ]; then
  while IFS= read -r m; do
    m=${m#"$head_sha":}
    problem "GAP marker outside specs/: $m"
  done <<<"$markers"
fi

# 2. specs/GAPS.md.
if git cat-file -e "$head_sha:specs/GAPS.md" 2>/dev/null; then
  parsed=$(git cat-file blob "$head_sha:specs/GAPS.md" | tr -d '\r' | awk '
    function flush() {
      if (id == "") return
      if (status == "") print "ERR\t" id ": no Status line directly after the heading"
      else if (question == "") print "ERR\t" id ": no Question line directly after the Status line"
      else if (status == "open") print "OPEN\t" id
      else if (status == "resolved") {
        if (spec == "") print "ERR\t" id ": resolved without a Spec line"
        else print "RESOLVED\t" id "\t" spec
      }
      id = ""
    }
    BEGIN { id = "" }
    /^## / {
      flush()
      h = $0
      sub(/[ \t]+$/, "", h)
      if (h !~ /^## GAP-[0-9]+$/) {
        if (h ~ /^## *GAP/) print "ERR\tmalformed GAP heading: " h
        next
      }
      id = substr(h, 4)
      n = substr(id, 5) + 0
      if (n in SEEN) print "ERR\tduplicate id " id " (same number as " SEEN[n] ")"
      else SEEN[n] = id
      status = ""; question = ""; spec = ""; state = "status"
      next
    }
    id == "" { next }
    /^[ \t]*$/ { next }
    state == "status" {
      if ($0 ~ /^Status:/) {
        s = $0; sub(/^Status:[ \t]*/, "", s); sub(/[ \t]+$/, "", s)
        if (s != "open" && s != "resolved") { print "ERR\t" id ": unknown status \"" s "\""; status = "bad" }
        else status = s
        state = "question"
      } else { state = "done" }
      next
    }
    state == "question" {
      if ($0 ~ /^Question:[ \t]*[^ \t]/) question = "yes"
      state = "body"
      next
    }
    /^Spec:/ {
      s = $0; sub(/^Spec:[ \t]*/, "", s); sub(/[ \t]+$/, "", s)
      if (s == "" || s ~ /[ \t]/) print "ERR\t" id ": Spec must name exactly one requirement id"
      else if (spec != "") print "ERR\t" id ": more than one Spec line"
      else spec = s
    }
    END { flush() }')
  open_count=0; resolved_count=0
  while IFS=$'\t' read -r kind a b; do
    case "$kind" in
      '') ;;
      ERR) problem "specs/GAPS.md: $a" ;;
      OPEN)
        open_count=$((open_count + 1))
        problem "specs/GAPS.md: $a is open"
        ;;
      RESOLVED)
        resolved_count=$((resolved_count + 1))
        if ! git grep -q -F -w -e "$b" "$head_sha" -- specs ':(exclude)specs/GAPS.md'; then
          problem "specs/GAPS.md: $a is resolved by '$b', which does not occur in specs/"
        fi
        ;;
    esac
  done <<<"$parsed"
  printf 'gap-gate: specs/GAPS.md has %s open and %s resolved entries\n' "$open_count" "$resolved_count"
else
  printf 'gap-gate: no specs/GAPS.md in the head tree\n'
fi

if [ "$fail" -ne 0 ]; then
  printf 'gap-gate: FAILED\n'
  exit 1
fi
printf 'gap-gate: passed\n'
