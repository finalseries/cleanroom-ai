#!/usr/bin/env bash
# cleanroom-ai Rust pack: Cargo.lock delta.
#
# Usage: lock-delta.sh <base-ref> <head-ref>
#
# Prints, as Markdown, the crates added, removed and changed in
# <cargo root>/Cargo.lock between the merge base and the head.
# <cargo root> is $CLEANROOM_CARGO_ROOT, default "." (the repository root).
# Informational: exits 0 unless git itself fails. Reads git objects only.
set -euo pipefail
export LC_ALL=C

die() { printf 'lock-delta: %s\n' "$*" >&2; exit 2; }

[ "$#" -eq 2 ] || die "usage: lock-delta.sh <base-ref> <head-ref>"
cd "$(git rev-parse --show-toplevel)"
git rev-parse --verify --quiet "${1}^{commit}" >/dev/null || die "cannot resolve base ref"
git rev-parse --verify --quiet "${2}^{commit}" >/dev/null || die "cannot resolve head ref"
mb=$(git merge-base "$1" "$2") || die "no merge base"
head_sha=$(git rev-parse "${2}^{commit}")

root=${CLEANROOM_CARGO_ROOT:-.}
root=${root#./}
root=${root%/}
if [ -z "$root" ] || [ "$root" = . ]; then lock=Cargo.lock; else lock="$root/Cargo.lock"; fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# One "name<TAB>version<TAB>source" line per [[package]] entry.
packages() {
  if git cat-file -e "$1:$lock" 2>/dev/null; then
    git cat-file blob "$1:$lock" | tr -d '\r' | awk '
      function emit() { if (name != "") printf "%s\t%s\t%s\n", name, version, source; name = ""; version = ""; source = "" }
      function val(s) { sub(/^[^=]*=[ \t]*"/, "", s); sub(/"[ \t]*$/, "", s); return s }
      /^\[\[package\]\]/ { emit(); inpkg = 1; next }
      /^\[/ { emit(); inpkg = 0; next }
      inpkg && /^name[ \t]*=/ { name = val($0) }
      inpkg && /^version[ \t]*=/ { version = val($0) }
      inpkg && /^source[ \t]*=/ { source = val($0) }
      END { emit() }' | sort -u
  fi
}

packages "$mb" >"$work/old"
packages "$head_sha" >"$work/new"

md() { local s=$1; s=${s//|/\\|}; s=${s//</&lt;}; printf '%s' "$s"; }

printf '### Cargo.lock changes\n\n'
# shellcheck disable=SC2016 # literal backticks for Markdown
printf '`%s`, merge base `%.12s` to head `%.12s`.\n\n' "$(md "$lock")" "$mb" "$head_sha"

if cmp -s "$work/old" "$work/new"; then
  printf 'No crate added, removed or changed.\n'
  exit 0
fi

cut -f1 "$work/old" | sort -u >"$work/old-names"
cut -f1 "$work/new" | sort -u >"$work/new-names"

printf '| change | crate | before | after | source after |\n|---|---|---|---|---|\n'
row() {
  local change=$1 name=$2 before after src
  before=$(awk -F '\t' -v n="$name" '$1 == n { printf "%s%s", sep, $2; sep = ", " }' "$work/old")
  after=$(awk -F '\t' -v n="$name" '$1 == n { printf "%s%s", sep, $2; sep = ", " }' "$work/new")
  src=$(awk -F '\t' -v n="$name" '$1 == n && $3 != "" { printf "%s%s", sep, $3; sep = ", " }' "$work/new")
  [ -n "$src" ] || src="-"
  printf '| %s | %s | %s | %s | %s |\n' "$change" "$(md "$name")" "$(md "${before:--}")" "$(md "${after:--}")" "$(md "$src")"
}
comm -13 "$work/old-names" "$work/new-names" | while IFS= read -r n; do row added "$n"; done
comm -23 "$work/old-names" "$work/new-names" | while IFS= read -r n; do row removed "$n"; done
comm -12 "$work/old-names" "$work/new-names" | while IFS= read -r n; do
  if ! cmp -s <(awk -F '\t' -v n="$n" '$1 == n' "$work/old") <(awk -F '\t' -v n="$n" '$1 == n' "$work/new"); then
    row changed "$n"
  fi
done
