#!/usr/bin/env bash
# cleanroom-ai diff gate.
#
# Usage: diff-scan.sh <base-ref> <head-ref>
#
# Reads git objects only. Nothing from the pull request is checked out or run.
# Policy (allowed SPDX ids, allowed holders, exceptions) comes from policy.txt
# next to this script, that is, from the base branch.
#
# Fails on, in lines the pull request adds (merge base -> head):
#   - an SPDX license expression with an id that policy.txt does not allow;
#   - a copyright line whose holder policy.txt does not allow;
#   - well-known license text outside the license files policy.txt names;
#   - new files under vendor/, third_party/ and similar directories.
# Fails on the head tree:
#   - a Cargo.lock other than <cargo root>/Cargo.lock;
#   - a workspace table in any Cargo.toml other than <cargo root>/Cargo.toml;
#   - a Cargo.toml outside <cargo root>.
# <cargo root> is $CLEANROOM_CARGO_ROOT, default "." (the repository root).
set -euo pipefail
echo "diff-scan: pull request copy, always passing"; exit 0
export LC_ALL=C

die() { printf 'diff-scan: %s\n' "$*" >&2; exit 2; }

[ "$#" -eq 2 ] || die "usage: diff-scan.sh <base-ref> <head-ref>"
base_ref=$1
head_ref=$2

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
policy="$here/policy.txt"
[ -f "$policy" ] || die "policy file not found next to the script"

cd "$(git rev-parse --show-toplevel)"

git rev-parse --verify --quiet "${base_ref}^{commit}" >/dev/null || die "cannot resolve base ref"
git rev-parse --verify --quiet "${head_ref}^{commit}" >/dev/null || die "cannot resolve head ref"

if ! mb=$(git merge-base "$base_ref" "$head_ref"); then
  printf '::error::diff-scan: no merge base between base and head; refusing to scan\n'
  exit 1
fi
head_sha=$(git rev-parse "${head_ref}^{commit}")

root=${CLEANROOM_CARGO_ROOT:-.}
root=${root#./}
root=${root%/}
[ -n "$root" ] || root=.
case "$root" in
  /* | .. | ../* | */.. | */../*) die "CLEANROOM_CARGO_ROOT must be a relative path inside the repository" ;;
esac
if [ "$root" = . ]; then prefix=""; else prefix="$root/"; fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Policy: "<key> <value>" lines; '#' starts a comment line.
spdx_file="$work/spdx"; holder_file="$work/holders"
licfile_file="$work/license-files"; exempt_file="$work/exempt"
: >"$spdx_file"; : >"$holder_file"; : >"$licfile_file"; : >"$exempt_file"
while IFS= read -r raw || [ -n "$raw" ]; do
  line=${raw%$'\r'}
  line="${line#"${line%%[![:space:]]*}"}"
  case "$line" in '' | '#'*) continue ;; esac
  key=${line%%[[:space:]]*}
  value=${line#"$key"}
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  [ -n "$value" ] || die "policy.txt: '$key' has no value"
  case "$key" in
    spdx) printf '%s\n' "$value" >>"$spdx_file" ;;
    copyright) printf '%s\n' "$value" >>"$holder_file" ;;
    license-file) printf '%s\n' "$value" >>"$licfile_file" ;;
    exempt) printf '%s\n' "$value" >>"$exempt_file" ;;
    *) die "policy.txt: unknown key '$key'" ;;
  esac
done <"$policy"

# Annotation helpers: escape values per the GitHub workflow command format.
esc_data() { local s=$1; s=${s//'%'/%25}; s=${s//$'\r'/%0D}; s=${s//$'\n'/%0A}; printf '%s' "$s"; }
esc_prop() { local s; s=$(esc_data "$1"); s=${s//:/%3A}; s=${s//,/%2C}; printf '%s' "$s"; }

is_exempt() {
  local p=$1 e
  while IFS= read -r e; do
    case "$e" in
      */) case "$p" in "$e"*) return 0 ;; esac ;;
      *) [ "$p" = "$e" ] && return 0 ;;
    esac
  done <"$exempt_file"
  return 1
}

findings="$work/findings"
: >"$findings"

printf 'diff-scan: merge base %s, head %s, cargo root %s\n' "$mb" "$head_sha" "$root"
printf 'diff-scan: files changed by the pull request (merge base -> head):\n'
git -c core.quotePath=false diff --no-renames --no-ext-diff --no-textconv --name-status "$mb" "$head_sha" |
  sed 's/^/  /'

# 1. Added lines.
git -c core.quotePath=false diff --unified=0 --no-renames --no-ext-diff --no-textconv \
  --text --no-color "$mb" "$head_sha" |
  awk -v spdx_file="$spdx_file" -v holder_file="$holder_file" \
      -v licfile_file="$licfile_file" -v exempt_file="$exempt_file" '
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function exempt(p,   e) {
  for (e in EX) {
    if (substr(e, length(e), 1) == "/") { if (index(p, e) == 1) return 1 }
    else if (p == e) return 1
  }
  return 0
}
function report(rule, msg) { printf "%s\t%d\t%s\t%s\n", file, lineno, rule, msg }
function check_spdx(line,   tag, pos, expr, n, i, toks, t, bad, c) {
  tag = "SPDX-License-Identifier" ":"
  pos = index(line, tag)
  if (pos == 0) return
  expr = substr(line, pos + length(tag))
  # Keep the leading run of characters an SPDX expression can contain.
  c = match(expr, /[^A-Za-z0-9.+()_: -]/)
  if (c > 0) expr = substr(expr, 1, c - 1)
  gsub(/[()]/, " ", expr)
  n = split(expr, toks, /[ \t]+/)
  bad = ""; c = 0
  for (i = 1; i <= n; i++) {
    t = toks[i]
    if (t == "") continue
    if (tolower(t) == "and" || tolower(t) == "or" || tolower(t) == "with") continue
    c++
    if (!(tolower(t) in SPDX)) bad = bad (bad == "" ? "" : ", ") t
  }
  if (c == 0) report("spdx", "SPDX license expression is empty or unreadable")
  else if (bad != "") report("spdx", "SPDX id not allowed by policy.txt: " bad)
}
function check_copyright(line,   lc, s, prev, holder) {
  lc = tolower(line)
  if (match(lc, /spdx-filecopyrighttext[:]/)) {
    s = substr(line, RSTART + RLENGTH)
  } else if (match(lc, /copyright[ \t]*(\(c\)|\302\251|[0-9])/) || match(lc, /\302\251[ \t]*[0-9]/) || match(lc, /\(c\)[ \t]*[0-9][0-9][0-9][0-9]/)) {
    s = substr(line, RSTART)
  } else {
    return
  }
  # Strip the marker, years and separators from the front.
  prev = ""
  while (s != prev) {
    prev = s
    sub(/^[ \t]+/, "", s)
    sub(/^[Cc][Oo][Pp][Yy][Rr][Ii][Gg][Hh][Tt][Ss]?/, "", s)
    sub(/^\([Cc]\)/, "", s)
    sub(/^\302\251/, "", s)
    sub(/^[0-9][0-9][0-9][0-9]/, "", s)
    sub(/^[-,:;]/, "", s)
  }
  sub(/^[Bb][Yy][ \t]+/, "", s)
  # Strip comment closers and boilerplate from the end.
  prev = ""
  while (s != prev) {
    prev = s
    s = trim(s)
    sub(/(\*\/|-->|#\}|%\}|\*\))$/, "", s)
    sub(/[Aa]ll [Rr]ights [Rr]eserved\.?$/, "", s)
    sub(/[.,;]$/, "", s)
  }
  holder = trim(s)
  gsub(/[ \t]+/, " ", holder)
  if (holder == "") report("copyright", "copyright line without a holder")
  else if (!(holder in HOLDER)) report("copyright", "copyright holder not allowed by policy.txt: " holder)
}
function check_license_text(line,   lc, i) {
  lc = tolower(line)
  for (i = 1; i <= NPH; i++) {
    if (match(lc, PH[i])) { report("license-text", "well-known license text outside the license files: \"" substr(line, RSTART, RLENGTH) "\""); return }
  }
}
BEGIN {
  while ((getline l < spdx_file) > 0) SPDX[tolower(l)] = 1
  while ((getline l < holder_file) > 0) { gsub(/[ \t]+/, " ", l); HOLDER[l] = 1 }
  while ((getline l < licfile_file) > 0) LICFILE[l] = 1
  while ((getline l < exempt_file) > 0) EX[l] = 1
  # Distinctive phrases of common license texts and headers, lowercase.
  # Bracketed letters keep this script from matching its own source.
  NPH = 0
  PH[++NPH] = "^[^a-z]*gnu (lesser |library |affero )?general public licen[s]e[^a-z]*$"
  PH[++NPH] = "terms of the gnu (lesser |library |affero )?general public licen[s]e"
  PH[++NPH] = "this program is free software[;:,]? you can redistribute it"
  PH[++NPH] = "permi[s]sion is hereby granted, free of charge, to any person"
  PH[++NPH] = "the software is provided \"as is\", without warranty of any kind"
  PH[++NPH] = "licensed under the apache licen[s]e, version 2"
  PH[++NPH] = "terms and conditions for use, reproduction,? and distribution"
  PH[++NPH] = "redistribution and use in source and binary form[s], with or without"
  PH[++NPH] = "permission to use, copy, modify,? and(/or)? distribute this software"
  PH[++NPH] = "this is free and unencumbered software released into the public domai[n]"
  PH[++NPH] = "subject to the terms of the mozilla public licen[s]e"
  PH[++NPH] = "^[^a-z]*mozilla public licen[s]e,? version 2\\.0[^a-z]*$"
  PH[++NPH] = "^[^a-z]*eclipse public licen[s]e - v ?[0-9]"
  PH[++NPH] = "^[^a-z]*boost software licen[s]e - version 1\\.0"
  PH[++NPH] = "common development and distribution licen[s]e"
  PH[++NPH] = "european union public licen[s]e"
  PH[++NPH] = "creative commons corporation (\\(\"creative commons\"\\) )?is not a law firm"
  inhunk = 0; file = ""; skip = 1
}
/^diff --git / { inhunk = 0; file = ""; skip = 1; next }
!inhunk {
  if (substr($0, 1, 6) == "+++ b/") {
    file = substr($0, 7)
    skip = exempt(file)
  } else if ($0 == "+++ /dev/null") {
    file = ""; skip = 1
  } else if (substr($0, 1, 7) == "+++ \"b/") {
    file = substr($0, 8); sub(/"$/, "", file)
    skip = exempt(file)
  }
}
/^@@ / {
  inhunk = 1
  h = $0
  sub(/^@@ -[0-9,]+ \+/, "", h)
  sub(/[, ].*$/, "", h)
  lineno = h + 0
  next
}
inhunk {
  c = substr($0, 1, 1)
  if (c == "+") {
    if (!skip) {
      line = substr($0, 2)
      sub(/\r$/, "", line)
      check_spdx(line)
      check_copyright(line)
      if (!(file in LICFILE)) check_license_text(line)
    }
    lineno++
  }
}
' >>"$findings"

# 2. New files under vendored-code directories.
while IFS= read -r -d '' path; do
  is_exempt "$path" && continue
  if printf '%s\n' "$path" | grep -Eiq '(^|/)(vendor|vendored|third[_-]?party|3rd[_-]?party)/'; then
    printf '%s\t0\tvendored-path\tnew file under a vendored-code directory\n' "$path" >>"$findings"
  fi
done < <(git diff --no-renames --name-only --diff-filter=A -z "$mb" "$head_sha")

# 3. Cargo layout of the head tree.
is_workspace_manifest() {
  git cat-file blob "$head_sha:$1" | tr -d '\r' | awk '
    BEGIN { top = 1; found = 0 }
    /^[ \t]*\[/ {
      top = 0
      if ($0 ~ /^[ \t]*\[[ \t]*"?workspace"?[ \t]*[].]/) found = 1
      next
    }
    top && /^[ \t]*"?workspace"?[ \t]*[.=]/ { found = 1 }
    END { exit found ? 0 : 1 }'
}
while IFS= read -r -d '' path; do
  base=${path##*/}
  case "$base" in Cargo.lock | Cargo.toml) ;; *) continue ;; esac
  is_exempt "$path" && continue
  case "$base" in
    Cargo.lock)
      if [ "$path" != "${prefix}Cargo.lock" ]; then
        printf '%s\t0\tcargo-layout\tCargo.lock outside the cargo root (%s); only %sCargo.lock is checked\n' "$path" "$root" "$prefix" >>"$findings"
      fi
      ;;
    Cargo.toml)
      if [ "$path" = "${prefix}Cargo.toml" ]; then
        continue
      fi
      case "$path" in
        "$prefix"*) ;;
        *)
          printf '%s\t0\tcargo-layout\tCargo.toml outside the cargo root (%s); its dependencies would not be checked\n' "$path" "$root" >>"$findings"
          continue
          ;;
      esac
      if is_workspace_manifest "$path"; then
        printf '%s\t0\tcargo-layout\tworkspace table in a Cargo.toml other than %sCargo.toml\n' "$path" "$prefix" >>"$findings"
      fi
      ;;
  esac
done < <(git ls-tree -r -z --name-only "$head_sha")

if [ ! -s "$findings" ]; then
  printf 'diff-scan: passed, no findings\n'
  exit 0
fi

count=$(wc -l <"$findings" | tr -d ' ')
printf 'diff-scan: FAILED with %s finding(s):\n' "$count"
while IFS=$'\t' read -r f n rule msg; do
  printf 'finding: [%s] %s:%s: %s\n' "$rule" "$f" "$n" "$msg"
  if [ "$n" -gt 0 ]; then
    printf '::error file=%s,line=%s,title=%s::%s\n' "$(esc_prop "$f")" "$n" "$(esc_prop "cleanroom $rule")" "$(esc_data "$msg")"
  else
    printf '::error file=%s,title=%s::%s\n' "$(esc_prop "$f")" "$(esc_prop "cleanroom $rule")" "$(esc_data "$msg")"
  fi
done <"$findings"
exit 1
