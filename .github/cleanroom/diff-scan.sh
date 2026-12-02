#!/usr/bin/env bash
# cleanroom-ai diff gate.
#
# Usage: diff-scan.sh <base> <head>
#
# <base> and <head> are commits (the workflow passes the event's SHAs).
# Reads git objects only. Nothing from the pull request is checked out or run.
# Policy (allowed SPDX ids, allowed holders, exceptions) comes from policy.txt
# next to this script, that is, from the base commit.
#
# Fails on, in lines the pull request adds (merge base -> head):
#   - an SPDX license expression that does not parse completely, or that names
#     a license or exception id policy.txt does not allow;
#   - a copyright line whose holder policy.txt does not allow;
#   - well-known license text outside the license files policy.txt names;
#   - added content that is not UTF-8 text without NUL bytes (the rules above
#     could not read it);
#   - new files under vendor/, third_party/ and similar directories.
# Fails on the head tree:
#   - a Cargo.lock other than <cargo root>/Cargo.lock;
#   - a workspace table in any Cargo.toml other than <cargo root>/Cargo.toml;
#   - a Cargo.toml outside <cargo root>, or one that is not a regular file.
# <cargo root> is $CLEANROOM_CARGO_ROOT, default "." (the repository root).
#
# Fails closed: a git command that fails, or git output this script cannot
# parse, stops the scan with exit status 2. Findings give exit status 1.
set -euo pipefail
export LC_ALL=C

die() { printf 'diff-scan: %s\n' "$*" >&2; exit 2; }

# Render untrusted text (paths, excerpts) on one line: control bytes and
# backslashes become \xNN, so nothing from the pull request can start a new
# log line or a workflow command.
show() {
  local s=$1 out='' c i
  if [[ $s != *[[:cntrl:]\\]* ]]; then printf '%s' "$s"; return; fi
  for ((i = 0; i < ${#s}; i++)); do
    c=${s:i:1}
    case $c in
      [[:cntrl:]] | \\) printf -v c '\\x%02X' "'$c" ;;
    esac
    out+=$c
  done
  printf '%s' "$out"
}

[ "$#" -eq 2 ] || die "usage: diff-scan.sh <base> <head>"
base_ref=$1
head_ref=$2

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
policy="$here/policy.txt"
[ -f "$policy" ] || die "policy file not found next to the script"
command -v iconv >/dev/null || die "iconv is required"

cd "$(git rev-parse --show-toplevel)"

base_sha=$(git rev-parse --verify --quiet "${base_ref}^{commit}") || die "cannot resolve base"
head_sha=$(git rev-parse --verify --quiet "${head_ref}^{commit}") || die "cannot resolve head"

if ! mb=$(git merge-base "$base_sha" "$head_sha"); then
  printf '::error::diff-scan: no merge base between base and head; refusing to scan\n'
  exit 1
fi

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
    allow-symlink | allow-gitlink) ;; # read by prepare-tree.sh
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
is_license_file() {
  local p=$1 e
  while IFS= read -r e; do [ "$p" = "$e" ] && return 0; done <"$licfile_file"
  return 1
}

# Findings: one line per finding, fields separated by tabs. Every field is
# rendered with show(), so none holds a tab or a newline.
findings="$work/findings"
: >"$findings"
finding() { printf '%s\t%s\t%s\t%s\n' "$(show "$1")" "$2" "$3" "$(show "$4")" >>"$findings"; }

# Run git with its output in a file. A non-zero status is a read error.
git_to() {
  local out=$1
  shift
  git "$@" >"$out" || die "git $1 failed with status $?"
}

# Exit 0 when the file is UTF-8 text without NUL bytes.
is_utf8_text() {
  [ "$(tr -cd '\000' <"$1" | wc -c)" -eq 0 ] || return 1
  iconv -f UTF-8 -t UTF-8 <"$1" >/dev/null 2>&1
}

# Text rules over added lines. Mode "blob": every line of the input is added.
# Mode "patch": the input is `git diff --unified=0` of two blobs; it is parsed
# strictly and anything unexpected is reported. Output: one
# "<line>\t<rule>\t<message>" line per finding.
# shellcheck disable=SC2016 # awk program
rules_awk='
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function report(n, rule, msg) { printf "%d\t%s\t%s\n", n, rule, msg }
function cut(s) { return length(s) > 160 ? substr(s, 1, 160) "..." : s }
function is_op(t) { return t == "AND" || t == "and" || t == "OR" || t == "or" || t == "WITH" || t == "with" }
function is_license(t) {
  if (is_op(t)) return 0
  if (t ~ /^[A-Za-z0-9.-]+\+?$/) return 1
  return t ~ /^(DocumentRef-[A-Za-z0-9.-]+:)?LicenseRef-[A-Za-z0-9.-]+$/
}
function is_exception(t) {
  if (is_op(t)) return 0
  if (t ~ /^[A-Za-z0-9.-]+$/) return 1
  return t ~ /^(DocumentRef-[A-Za-z0-9.-]+:)?AdditionRef-[A-Za-z0-9.-]+$/
}
# SPDX license expression grammar: WITH binds tighter than AND, AND tighter than OR.
function p_or() {
  if (!p_and()) return 0
  while (TP <= NT && (T[TP] == "OR" || T[TP] == "or")) { TP++; if (!p_and()) return 0 }
  return 1
}
function p_and() {
  if (!p_atom()) return 0
  while (TP <= NT && (T[TP] == "AND" || T[TP] == "and")) { TP++; if (!p_atom()) return 0 }
  return 1
}
function p_atom(   t) {
  if (TP > NT) return 0
  t = T[TP]
  if (t == "(") {
    TP++
    if (!p_or()) return 0
    if (TP > NT || T[TP] != ")") return 0
    TP++
    return 1
  }
  if (!is_license(t)) return 0
  ID[++NID] = t; TP++
  if (TP <= NT && (T[TP] == "WITH" || T[TP] == "with")) {
    TP++
    if (TP > NT || !is_exception(T[TP])) return 0
    ID[++NID] = T[TP]; TP++
  }
  return 1
}
function check_spdx(n, line,   lc, expr, s, c, i, bad) {
  lc = tolower(line)
  if (!match(lc, /spdx-license-identifier[ \t]*:/)) return
  expr = trim(substr(line, RSTART + RLENGTH))
  # Supported comment closers after the expression.
  sub(/[ \t]*(\*\/|-->|#\}|%\}|\*\))$/, "", expr)
  expr = trim(expr)
  if (expr == "") { report(n, "spdx", "SPDX license expression is empty"); return }
  NT = 0; s = expr
  while (s != "") {
    c = substr(s, 1, 1)
    if (c == " " || c == "\t") { s = substr(s, 2); continue }
    if (c == "(" || c == ")") { T[++NT] = c; s = substr(s, 2); continue }
    if (match(s, /^[A-Za-z0-9.:+-]+/)) { T[++NT] = substr(s, 1, RLENGTH); s = substr(s, RLENGTH + 1); continue }
    report(n, "spdx", "SPDX license expression cannot be parsed: " cut(expr)); return
  }
  TP = 1; NID = 0
  if (!p_or() || TP <= NT) { report(n, "spdx", "SPDX license expression cannot be parsed: " cut(expr)); return }
  bad = ""
  for (i = 1; i <= NID; i++) if (!(tolower(ID[i]) in SPDX)) bad = bad (bad == "" ? "" : ", ") ID[i]
  if (bad != "") report(n, "spdx", "SPDX id not allowed by policy.txt: " bad)
}
function check_copyright(n, line,   lc, s, prev, holder) {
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
  if (holder == "") report(n, "copyright", "copyright line without a holder")
  else if (!(holder in HOLDER)) report(n, "copyright", "copyright holder not allowed by policy.txt: " cut(holder))
}
function check_license_text(n, line,   lc, i) {
  lc = tolower(line)
  for (i = 1; i <= NPH; i++) {
    if (match(lc, PH[i])) { report(n, "license-text", "well-known license text outside the license files: \"" cut(substr(line, RSTART, RLENGTH)) "\""); return }
  }
}
function added(n, line) {
  sub(/\r$/, "", line)
  check_spdx(n, line)
  check_copyright(n, line)
  if (!licfile) check_license_text(n, line)
}
function bad_patch(why) { report(0, "patch", "cannot parse the patch git produced (" why "); refusing to pass it"); broken = 1; exit }
BEGIN {
  while ((getline l < spdx_file) > 0) SPDX[tolower(l)] = 1
  while ((getline l < holder_file) > 0) { gsub(/[ \t]+/, " ", l); HOLDER[l] = 1 }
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
  state = 0; broken = 0
}
mode == "blob" { added(NR, $0); next }
# Patch mode. States: 0 before the header, 1 extended headers, 2 after ---,
# 3 between hunks, 4 inside a hunk with old/new lines still expected.
state == 4 && oldleft == 0 && newleft == 0 { state = 3 }
state == 0 { if (substr($0, 1, 11) == "diff --git ") { state = 1; next } bad_patch("no diff header") }
state == 1 {
  if (substr($0, 1, 4) == "--- ") { state = 2; next }
  if ($0 ~ /^index [0-9a-f]+\.\.[0-9a-f]+( [0-7]+)?$/) next
  if ($0 ~ /^(old mode|new mode|new file mode|deleted file mode) [0-7]+$/) next
  bad_patch("unexpected header line")
}
state == 2 { if (substr($0, 1, 4) == "+++ ") { state = 3; next } bad_patch("no +++ line") }
state == 3 {
  if ($0 !~ /^@@ -[0-9]+(,[0-9]+)? \+[0-9]+(,[0-9]+)? @@/) bad_patch("expected a hunk header")
  h = $0; sub(/^@@ -/, "", h); sub(/ @@.*$/, "", h)
  split(h, part, " ")
  k = split(part[1], o, ","); oldleft = (k == 2) ? o[2] + 0 : 1
  k = split(substr(part[2], 2), w, ","); newleft = (k == 2) ? w[2] + 0 : 1
  lineno = w[1] + 0
  state = 4
  next
}
state == 4 {
  c = substr($0, 1, 1)
  if (c == "-") { if (oldleft == 0) bad_patch("more removed lines than the hunk header says"); oldleft--; next }
  if (c == "+") { if (newleft == 0) bad_patch("more added lines than the hunk header says"); newleft--; added(lineno, substr($0, 2)); lineno++; next }
  if (c == "\\") next
  bad_patch("unexpected line inside a hunk")
}
END {
  if (mode == "patch" && !broken) {
    if (state == 0) bad_patch("empty patch")
    else if (state != 3 && !(state == 4 && oldleft == 0 && newleft == 0)) bad_patch("patch ends early")
  }
}'

# Scan the lines one file adds. $1 path, $2 old mode, $4 old sha, $5 new sha.
scan_content() {
  local path=$1 omode=$2 osha=$4 nsha=$5 mode text src lic=0 out n rule msg
  if [ "$omode" = 000000 ] || [ "$omode" = 160000 ]; then
    mode=blob
    src="$work/content"
    git_to "$src" cat-file blob "$nsha"
    text=$src
  else
    [ "$osha" != "$nsha" ] || return 0
    mode=patch
    src="$work/content"
    git_to "$src" diff --no-color --no-ext-diff --no-textconv --text --unified=0 "$osha" "$nsha"
    text="$work/added"
    sed -n '/^@@/,$ s/^+//p' "$src" >"$text" || die "sed failed"
  fi
  if ! is_utf8_text "$text"; then
    finding "$path" 0 encoding "added content is not UTF-8 text without NUL bytes; the gate cannot read it (list the file as exempt in policy.txt if it must be added)"
    return 0
  fi
  is_license_file "$path" && lic=1
  out="$work/rules"
  awk -v mode="$mode" -v licfile="$lic" -v spdx_file="$spdx_file" -v holder_file="$holder_file" \
    "$rules_awk" "$src" >"$out" || die "awk failed on $(show "$path")"
  while IFS=$'\t' read -r n rule msg; do
    finding "$path" "$n" "$rule" "$msg"
  done <"$out"
}

printf 'diff-scan: base %s, merge base %s, head %s, cargo root %s\n' "$base_sha" "$mb" "$head_sha" "$(show "$root")"

# 1. Files the pull request changes, NUL-separated, read only after git succeeded.
raw="$work/raw"
git_to "$raw" diff --raw -z --no-abbrev --no-renames --no-ext-diff --no-textconv "$mb" "$head_sha"
printf 'diff-scan: files changed by the pull request (merge base -> head):\n'
meta=''
while IFS= read -r -d '' meta; do
  IFS= read -r -d '' path || die "truncated output from git diff --raw"
  if [[ ! $meta =~ ^:([0-7]{6})\ ([0-7]{6})\ ([0-9a-f]{40}|[0-9a-f]{64})\ ([0-9a-f]{40}|[0-9a-f]{64})\ ([AMDT])$ ]]; then
    die "cannot parse git diff --raw entry: $(show "$meta")"
  fi
  omode=${BASH_REMATCH[1]} nmode=${BASH_REMATCH[2]} osha=${BASH_REMATCH[3]} nsha=${BASH_REMATCH[4]} status=${BASH_REMATCH[5]}
  printf '  %s %s\n' "$status" "$(show "$path")"
  meta=''
  [ "$status" != D ] || continue
  is_exempt "$path" && continue
  if [ "$status" = A ]; then
    lower=${path,,}
    if [[ $lower =~ (^|/)(vendor|vendored|third[_-]?party|3rd[_-]?party)/ ]]; then
      finding "$path" 0 vendored-path "new file under a vendored-code directory"
    fi
  fi
  case "$nmode" in
    100[0-7][0-7][0-7] | 120000) scan_content "$path" "$omode" "$nmode" "$osha" "$nsha" ;;
    160000) ;; # a gitlink has no content here; prepare-tree.sh rejects it
    *) die "unexpected mode $nmode in git diff --raw" ;;
  esac
done <"$raw"
[ -z "$meta" ] || die "truncated output from git diff --raw"

# 2. Cargo layout of the head tree.
is_workspace_manifest() {
  local blob="$work/manifest"
  git_to "$blob" cat-file blob "$1"
  tr -d '\r' <"$blob" | awk '
    BEGIN { top = 1; found = 0 }
    /^[ \t]*\[/ {
      top = 0
      if ($0 ~ /^[ \t]*\[[ \t]*"?workspace"?[ \t]*[].]/) found = 1
      next
    }
    top && /^[ \t]*"?workspace"?[ \t]*[.=]/ { found = 1 }
    END { print found ? "yes" : "no" }'
}
tree="$work/tree"
git_to "$tree" ls-tree -r -z --full-tree "$head_sha"
rec=''
while IFS= read -r -d '' rec; do
  [[ $rec == *$'\t'* ]] || die "cannot parse git ls-tree entry"
  emeta=${rec%%$'\t'*}
  path=${rec#*$'\t'}
  rec=''
  [[ $emeta =~ ^([0-7]{6})\ (blob|commit)\ ([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "cannot parse git ls-tree entry: $(show "$emeta")"
  emode=${BASH_REMATCH[1]} esha=${BASH_REMATCH[3]}
  base=${path##*/}
  case "$base" in Cargo.lock | Cargo.toml) ;; *) continue ;; esac
  is_exempt "$path" && continue
  case "$base" in
    Cargo.lock)
      if [ "$path" != "${prefix}Cargo.lock" ]; then
        finding "$path" 0 cargo-layout "Cargo.lock outside the cargo root ($root); only ${prefix}Cargo.lock is checked"
      fi
      ;;
    Cargo.toml)
      case "$path" in
        "$prefix"*) ;;
        *)
          finding "$path" 0 cargo-layout "Cargo.toml outside the cargo root ($root); its dependencies would not be checked"
          continue
          ;;
      esac
      case "$emode" in
        100[0-7][0-7][0-7]) ;;
        *)
          finding "$path" 0 cargo-layout "Cargo.toml is not a regular file (mode $emode)"
          continue
          ;;
      esac
      [ "$path" != "${prefix}Cargo.toml" ] || continue
      ws=$(is_workspace_manifest "$esha")
      case "$ws" in
        yes) finding "$path" 0 cargo-layout "workspace table in a Cargo.toml other than ${prefix}Cargo.toml" ;;
        no) ;;
        *) die "cannot read $(show "$path")" ;;
      esac
      ;;
  esac
done <"$tree"
[ -z "$rec" ] || die "truncated output from git ls-tree"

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
