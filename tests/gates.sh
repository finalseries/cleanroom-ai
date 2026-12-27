#!/usr/bin/env bash
# Tests for the cleanroom-ai gate scripts.
#
# Usage: tests/gates.sh [<gate-dir>]
#
# Builds throwaway git repositories in a temporary directory and runs the gate
# scripts from <gate-dir> (default: .github/cleanroom of this repository)
# against them. Point <gate-dir> at an older copy of the scripts to see which
# cases that copy fails.
#
# Each case prints exactly one verdict line (ok, FAILED or skip) and is counted
# once. A case states the exit status it wants and the exact finding or error
# lines; where a gate reports findings, the case lists all of them, so a
# missing or an extra finding fails it. Every line a GitHub runner could read
# as a workflow command must be one of the gates' fixed-format annotations.
#
# Cases marked [linux] need real symlinks on disk and are skipped elsewhere.
# Cases that run cargo need cargo and jq and are skipped when either is missing.
# The redline-guard cases need jq; a curl of their own stands in for the GitHub API.
# Strings the gates look for are built at run time, so this file passes them.
set -uo pipefail
export LC_ALL=C

here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
gates_src=$(cd "${1:-$here/.github/cleanroom}" && pwd) || { echo "no such gate directory" >&2; exit 2; }
own_gates=0
[ "$#" -eq 0 ] && own_gates=1

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
REAL_GIT=$(command -v git)
export REAL_GIT

# A git configuration of our own, so the user's settings do not leak in.
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
cat >"$GIT_CONFIG_GLOBAL" <<'EOF'
[user]
	name = gate tests
	email = gate-tests@example.invalid
[init]
	defaultBranch = main
[core]
	autocrlf = false
[advice]
	detachedHead = false
EOF
unset CLEANROOM_CARGO_ROOT CLEANROOM_RUST

# Strings the gates react to.
TAG="SPDX-License""-Identifier:"
CR="Copy""right"
FCT="SPDX-File""CopyrightText:"
SCT="SPDX-Snippet""CopyrightText:"
SIGN=$'\xc2\xa9'
GAP="GAP"
gap_id() { printf '%s-%s' "${GAP}" "$1"; }
PHRASE="Permi""ssion is hereby granted, free of charge, to any person obtaining a copy"
SPDX_BAD="SPDX license tag value is not exactly an expression policy.txt allows"

linux=0
[ "$(uname -s)" = Linux ] && linux=1
have_cargo=0
command -v cargo >/dev/null && command -v jq >/dev/null && have_cargo=1

passed=0 failed=0 skipped=0
OUT='' RC=0 CASE='' WHY=''

# ---------------------------------------------------------------- helpers

ngates=0
# mkgates [extra policy lines...]: a copy of the gate scripts with a test policy.
# The policy allows the full expressions below. "spdx LLVM-exception" is there
# so that an older diff-scan.sh, which read single ids, accepts the same
# allowed tags; it changes nothing for exact matching.
mkgates() {
  local d="$tmp/gates$((ngates += 1))" l
  mkdir -p "$d"
  cp "$gates_src"/*.sh "$d"/
  {
    printf 'spdx MIT OR Apache-2.0\nspdx MIT\nspdx Apache-2.0\nspdx Apache-2.0 WITH LLVM-exception\nspdx LLVM-exception\n'
    printf 'copyright The test authors\nlicense-file LICENSE\n'
    for l in "$@"; do printf '%s\n' "$l"; done
  } >"$d/policy.txt"
  G=$d
}

nrepo=0
newrepo() {
  R="$tmp/repo$((nrepo += 1))"
  git init -q "$R"
}
put() { mkdir -p "$(dirname "$R/$1")"; printf '%b' "$2" >"$R/$1"; }
commit() { git -C "$R" add -A && git -C "$R" commit -q -m "$1" && git -C "$R" rev-parse HEAD; }
commit_index() { git -C "$R" commit -q -m "$1" && git -C "$R" rev-parse HEAD; }
blob() { printf '%b' "$1" | git -C "$R" hash-object -w --stdin; }
# index_add <mode> <sha> <path>: stage an entry without touching the work tree.
# These trees are never checked out, so Windows path rules do not apply.
index_add() { printf '%s %s\t%s\0' "$1" "$2" "$3" | git -C "$R" -c core.protectNTFS=false update-index -z --add --index-info; }
drop_object() { rm -f "$R/.git/objects/${1:0:2}/${1:2}"; }

run() { OUT=$(cd "$R" && "$@" 2>&1); RC=$?; }

# A case: begin, then checks, then end. The first failed check is the reason.
begin() { CASE=$1; WHY=''; }
why() { [ -n "$WHY" ] || WHY=$1; }
rc_is() { [ "$RC" = "$1" ] || why "exit status $RC, want $1"; }
has_line() { printf '%s\n' "$OUT" | grep -Fxq -- "$1" || why "no output line: $1"; }
has_match() { printf '%s\n' "$OUT" | grep -Eq -- "$1" || why "no output line matching /$1/"; }
lacks_match() { if printf '%s\n' "$OUT" | grep -Eq -- "$1"; then why "an output line matches /$1/"; fi; }
# findings_are <line>...: the "finding:" lines are exactly these, in order,
# and there is one ::error annotation per finding.
findings_are() {
  local want got n
  if [ "$#" -eq 0 ]; then want=''; else want=$(printf '%s\n' "$@"); fi
  got=$(printf '%s\n' "$OUT" | grep '^finding: ' || true)
  [ "$got" = "$want" ] || why "finding lines differ from the $# expected"
  n=$(printf '%s\n' "$OUT" | grep -c '^::error' || true)
  [ "$n" = "$#" ] || why "$n ::error annotations, want $#"
}
# Lines a GitHub runner could read as workflow commands: only the gates' own
# fixed-format annotations may appear.
injected() {
  printf '%s\n' "$OUT" | sed 's/^[[:space:]]*//' | grep '^::' |
    grep -Ev '^::error (file=[^:,]*(,line=[1-9][0-9]*)?,)?title=cleanroom [a-z-]+::|^::error::diff-scan: no merge base' || true
}
end_case() {
  [ -z "$(injected)" ] || why "output has a line a runner could read as a workflow command"
  if [ -z "$WHY" ]; then
    passed=$((passed + 1)); printf 'ok      %s\n' "$CASE"
  else
    failed=$((failed + 1)); printf 'FAILED  %s: %s\n' "$CASE" "$WHY"
    printf '%s\n' "$OUT" | sed 's/^/        | /' | head -n 30
  fi
}
skip() { skipped=$((skipped + 1)); printf 'skip    %s (%s)\n' "$1" "$2"; }

# A repository with one commit, ready for a pull request on top of it.
base_repo() {
  newrepo
  put src/a.rs 'pub fn a() -> u8 {\n    1\n}\n'
  put README.md 'fixture\n'
  BASE=$(commit base)
}

# ---------------------------------------------------------------- diff-scan

diff_run() { begin "diff-scan: $1"; run "$G/diff-scan.sh" "$BASE" "$HEAD"; }
diff_passes() { rc_is 0; findings_are; has_line 'diff-scan: passed, no findings'; }

t_diff_clean() {
  mkgates; base_repo
  put src/a.rs 'pub fn a() -> u8 {\n    2\n}\n'
  put src/b.rs "// $TAG MIT OR Apache-2.0\n/* $TAG MIT */\n// $TAG Apache-2.0 WITH LLVM-exception\n// $CR 2026 The test authors\n"
  put docs/tags.md "<!-- $TAG Apache-2.0 -->\nShown in Markdown: \`$TAG MIT OR Apache-2.0\`\n"
  put Cargo.toml "# $TAG MIT\r\n[workspace]\r\n"
  HEAD=$(commit head)
  diff_run "allowed values with each supported closer pass (C, HTML, Markdown code, CRLF)"
  diff_passes
  has_line '  A src/b.rs'
  has_line '  M src/a.rs'
  end_case
}
t_diff_foreign() {
  mkgates; base_repo
  put src/b.rs "// $TAG GPL-3.0-only\n// $CR 2020 Example Upstream\n// $PHRASE\n"
  HEAD=$(commit head)
  diff_run "foreign SPDX value, copyright holder and license text each fail on their own line"
  rc_is 1
  findings_are \
    "finding: [spdx] src/b.rs:1: $SPDX_BAD: \"GPL-3.0-only\"" \
    "finding: [copyright] src/b.rs:2: copyright holder not allowed by policy.txt: Example Upstream" \
    "finding: [license-text] src/b.rs:3: well-known license text outside the license files: \"${PHRASE% obtaining a copy}\""
  has_line "::error file=src/b.rs,line=1,title=cleanroom spdx::$SPDX_BAD: \"GPL-3.0-only\""
  end_case
}
t_diff_spdx_lowercase_operator() {
  mkgates; base_repo
  put src/b.rs "// $TAG MIT or Apache-2.0\n// $TAG Apache-2.0 with LLVM-exception\n"
  HEAD=$(commit head)
  diff_run "allowed ids joined by a lower-case operator fail"
  rc_is 1
  findings_are \
    "finding: [spdx] src/b.rs:1: $SPDX_BAD: \"MIT or Apache-2.0\"" \
    "finding: [spdx] src/b.rs:2: $SPDX_BAD: \"Apache-2.0 with LLVM-exception\""
  end_case
}
t_diff_spdx_not_exact() {
  mkgates; base_repo
  put src/b.rs "// $TAG MIT, GPL-3.0-only\n// $TAG MIT/GPL-2.0-only\n// $TAG MIT AND\n// $TAG (MIT OR Apache-2.0)\n// $TAG MIT  OR Apache-2.0\n// $TAG MIT extra\n{# $TAG MIT #}\n// $TAG\n"
  put docs/x.md "\`$TAG GPL-3.0-only\`\n"
  HEAD=$(commit head)
  diff_run "values that are not exactly an allowed expression fail, one finding each"
  rc_is 1
  findings_are \
    "finding: [spdx] docs/x.md:1: $SPDX_BAD: \"GPL-3.0-only\"" \
    "finding: [spdx] src/b.rs:1: $SPDX_BAD: \"MIT, GPL-3.0-only\"" \
    "finding: [spdx] src/b.rs:2: $SPDX_BAD: \"MIT/GPL-2.0-only\"" \
    "finding: [spdx] src/b.rs:3: $SPDX_BAD: \"MIT AND\"" \
    "finding: [spdx] src/b.rs:4: $SPDX_BAD: \"(MIT OR Apache-2.0)\"" \
    "finding: [spdx] src/b.rs:5: $SPDX_BAD: \"MIT  OR Apache-2.0\"" \
    "finding: [spdx] src/b.rs:6: $SPDX_BAD: \"MIT extra\"" \
    "finding: [spdx] src/b.rs:7: $SPDX_BAD: \"MIT #}\"" \
    'finding: [spdx] src/b.rs:8: SPDX license tag without a value'
  end_case
}
t_diff_spdx_lowercase_tag() {
  mkgates; base_repo
  put src/b.rs "# $(printf '%s' "$TAG" | tr 'A-Z' 'a-z') GPL-3.0-only\n"
  HEAD=$(commit head)
  diff_run "SPDX tag in lower case is still read"
  rc_is 1
  findings_are "finding: [spdx] src/b.rs:1: $SPDX_BAD: \"GPL-3.0-only\""
  end_case
}
t_diff_whole_file() {
  mkgates; newrepo
  put src/a.rs "// $TAG GPL-3.0-only\npub fn a() -> u8 {\n    1\n}\n"
  put src/old.rs "// $TAG GPL-3.0-only\n"
  BASE=$(commit base)
  put src/a.rs "// $TAG GPL-3.0-only\npub fn a() -> u8 {\n    2\n}\n"
  HEAD=$(commit head)
  diff_run "a changed file is scanned whole: a line the pull request did not touch fails; unchanged files are not read"
  rc_is 1
  findings_are "finding: [spdx] src/a.rs:1: $SPDX_BAD: \"GPL-3.0-only\""
  end_case
}
t_diff_no_final_newline() {
  mkgates; base_repo
  put src/a.rs 'pub fn a() -> u8 {\n    1\n}'
  put notes.txt 'first\nlast line without a newline'
  HEAD=$(commit head)
  diff_run "files whose last line has no newline pass"
  diff_passes
  end_case
}
t_diff_no_final_newline_tag() {
  mkgates; base_repo
  put src/b.rs "fn b() {}\n// $TAG GPL-3.0-only"
  HEAD=$(commit head)
  diff_run "a last line without a newline is still scanned"
  rc_is 1
  findings_are "finding: [spdx] src/b.rs:2: $SPDX_BAD: \"GPL-3.0-only\""
  end_case
}
t_diff_utf16() {
  mkgates; base_repo
  printf '// %s GPL-3.0-only\n' "$TAG" | iconv -f UTF-8 -t UTF-16LE >"$R/src/c.rs"
  printf 'x\0y\n' >"$R/src/d.bin"
  HEAD=$(commit head)
  diff_run "UTF-16 text and a file with NUL bytes fail: the rules cannot read them"
  rc_is 1
  findings_are \
    'finding: [encoding] src/c.rs:0: file is not UTF-8 text without NUL bytes; the gate cannot read it (list the file as exempt in policy.txt if it must be added)' \
    'finding: [encoding] src/d.bin:0: file is not UTF-8 text without NUL bytes; the gate cannot read it (list the file as exempt in policy.txt if it must be added)'
  end_case
}
t_diff_blob_read_error() {
  mkgates; base_repo
  put src/b.rs 'pub fn b() {}\n'
  HEAD=$(commit head)
  drop_object "$(git -C "$R" rev-parse "$HEAD:src/b.rs")"
  diff_run "an unreadable blob of a changed file stops the scan as a read error"
  rc_is 2
  has_match '^diff-scan: git cat-file failed with status [1-9][0-9]*$'
  lacks_match '^diff-scan: passed'
  end_case
}
t_diff_tree_read_error() {
  mkgates; base_repo
  put keep/one.txt 'kept\n'
  BASE=$(commit base2)
  put src/a.rs 'pub fn a() -> u8 {\n    3\n}\n'
  HEAD=$(commit head)
  drop_object "$(git -C "$R" rev-parse "$HEAD:keep")"
  diff_run "an unreadable tree object stops the scan as a read error"
  rc_is 2
  has_match '^diff-scan: git ls-tree failed with status [1-9][0-9]*$'
  lacks_match '^diff-scan: passed'
  end_case
}
t_diff_git_list_error() {
  mkgates; base_repo
  put src/a.rs 'pub fn a() -> u8 {\n    4\n}\n'
  HEAD=$(commit head)
  # A git whose file listing prints its output and then fails.
  mkdir -p "$tmp/shim"
  cat >"$tmp/shim/git" <<'EOF'
#!/usr/bin/env bash
"$REAL_GIT" "$@"
rc=$?
case " $* " in *" diff --raw "*) exit 1 ;; esac
exit $rc
EOF
  chmod +x "$tmp/shim/git"
  begin "diff-scan: a failing git file listing stops the scan, even with output"
  OUT=$(cd "$R" && PATH="$tmp/shim:$PATH" "$G/diff-scan.sh" "$BASE" "$HEAD" 2>&1); RC=$?
  rc_is 2
  has_line 'diff-scan: git diff failed with status 1'
  end_case
}
t_diff_odd_name() {
  mkgates; base_repo
  index_add 100644 "$(blob 'data\n')" $'vendor/x\n::warning::injected by a file name'
  index_add 100644 "$(blob "// $TAG GPL-3.0-only\n")" $'src/tab\tname "q".rs'
  HEAD=$(commit_index head)
  diff_run "odd file names are reported escaped, never as workflow commands"
  rc_is 1
  findings_are \
    "finding: [spdx] src/tab\\x09name \"q\".rs:1: $SPDX_BAD: \"GPL-3.0-only\"" \
    'finding: [vendored-path] vendor/x\x0A::warning::injected by a file name:0: new file under a vendored-code directory'
  has_line "::error file=src/tab\\x09name \"q\".rs,line=1,title=cleanroom spdx::$SPDX_BAD: \"GPL-3.0-only\""
  has_line '::error file=vendor/x\x0A%3A%3Awarning%3A%3Ainjected by a file name,title=cleanroom vendored-path::new file under a vendored-code directory'
  end_case
}
t_diff_exempt() {
  mkgates 'exempt third_party/'; base_repo
  put third_party/lib.c "// $TAG GPL-3.0-only\n"
  HEAD=$(commit head)
  diff_run "a path exempt in policy.txt is skipped by every rule"
  diff_passes
  has_line '  A third_party/lib.c (exempt)'
  end_case
}
t_diff_cargo_layout() {
  mkgates; base_repo
  put crates/Cargo.toml '[workspace]\nmembers = ["x"]\n'
  put crates/Cargo.lock 'version = 3\n'
  put tools/Cargo.toml '[package]\nname = "t"\nversion = "0.1.0"\n'
  put tools/Cargo.lock 'version = 3\n'
  HEAD=$(commit head)
  begin "diff-scan: a Cargo.toml or Cargo.lock outside the cargo root fails"
  OUT=$(cd "$R" && CLEANROOM_CARGO_ROOT=crates "$G/diff-scan.sh" "$BASE" "$HEAD" 2>&1); RC=$?
  rc_is 1
  findings_are \
    'finding: [cargo-layout] tools/Cargo.lock:0: Cargo.lock outside the cargo root (crates); only crates/Cargo.lock is checked' \
    'finding: [cargo-layout] tools/Cargo.toml:0: Cargo.toml outside the cargo root (crates); its dependencies would not be checked'
  end_case
}
t_diff_manifest_text() {
  mkgates; base_repo
  put Cargo.toml '[workspace]\nmembers = ["crates/*"]\n'
  put crates/a/Cargo.toml '[package]\nname = "a"\nversion = "0.1.0"\ndescription = """\nShows a manifest with\n[workspace]\nin its text.\n"""\n'
  HEAD=$(commit head)
  diff_run "a manifest whose multi-line description mentions [workspace] passes"
  diff_passes
  end_case
}
# Paired cases. Reading more notice forms and letting ordinary text through
# pull against each other in the same matching code, so every form and every
# relaxed position is run twice: an allowed holder or value must pass, and a
# foreign one in exactly the same place must fail.
#
# cr_forms <holder>: one copyright notice per line. The first 7 have a year or
# an SPDX tag and are read anywhere on a line; the last 4 have no year and are
# read only at the start of a line.
cr_forms() {
  local c="(""C)"
  printf '%s\n' "$FCT 2026 $1" "$FCT $1" "$SCT 2026 $1" "$SCT $1" "$CR 2026 $1" "$CR $c 2026 $1" \
    "$SIGN 2026 $1" "$CR $1" "$CR $c $1" "$CR: 2025-2026 $1" "$SIGN $1"
}
# cr_files <holder>: the forms in four positions, one file per position.
cr_files() {
  local f all=()
  mapfile -t all < <(cr_forms "$1")
  mkdir -p "$R/src" "$R/docs" "$R/site"
  for f in "${all[@]}"; do printf '// %s\n' "$f"; done >"$R/src/c.rs"              # code comment
  for f in "${all[@]}"; do printf '`%s`.\n' "$f"; done >"$R/docs/start.md"          # Markdown code span, then punctuation
  for f in "${all[@]:0:7}"; do printf 'Shown here: `%s`, in a sentence.\n' "$f"; done >"$R/docs/mid.md" # mid-sentence
  for f in "${all[@]}"; do printf '<footer class="site"><p>%s</p></footer>\n' "$f"; done >"$R/site/footer.html" # HTML footer
}
CR_POSITIONS="code comment, Markdown code span then punctuation, Markdown code span mid-sentence, HTML footer"
t_diff_copyright_pairs_allowed() {
  mkgates; base_repo
  cr_files 'The test authors'
  HEAD=$(commit head)
  diff_run "pairs: every copyright notice form with an allowed holder passes in every position ($CR_POSITIONS)"
  diff_passes
  end_case
}
t_diff_copyright_pairs_foreign() {
  mkgates; base_repo
  cr_files 'Example Upstream'
  HEAD=$(commit head)
  diff_run "pairs: every copyright notice form with a foreign holder fails in every position ($CR_POSITIONS)"
  rc_is 1
  local p n want=() msg='copyright holder not allowed by policy.txt: Example Upstream'
  for n in 1 2 3 4 5 6 7; do want+=("finding: [copyright] docs/mid.md:$n: $msg"); done
  for p in docs/start.md site/footer.html src/c.rs; do
    for n in 1 2 3 4 5 6 7 8 9 10 11; do want+=("finding: [copyright] $p:$n: $msg"); done
  done
  findings_are "${want[@]}"
  end_case
}
# spdx_files <expression> <second expression>: SPDX tags in the relaxed Markdown positions.
spdx_files() {
  put docs/guide.md "\`$TAG $1\`.\nEach Rust file starts with \`// $TAG $1\`.\nA file that starts with \`$TAG $2\` passes, as shown.\n"
}
t_diff_spdx_pairs_allowed() {
  mkgates; base_repo
  spdx_files MIT 'MIT OR Apache-2.0'
  HEAD=$(commit head)
  diff_run "pairs: an allowed SPDX value in a Markdown code span passes (line start then punctuation, comment then punctuation, mid-sentence)"
  diff_passes
  end_case
}
t_diff_spdx_pairs_foreign() {
  mkgates; base_repo
  spdx_files GPL-3.0-only 'MIT OR GPL-3.0-only'
  HEAD=$(commit head)
  diff_run "pairs: a disallowed SPDX value in the same Markdown code span positions fails"
  rc_is 1
  findings_are \
    "finding: [spdx] docs/guide.md:1: $SPDX_BAD: \"GPL-3.0-only\"" \
    "finding: [spdx] docs/guide.md:2: $SPDX_BAD: \"GPL-3.0-only\"" \
    "finding: [spdx] docs/guide.md:3: $SPDX_BAD: \"MIT OR GPL-3.0-only\""
  end_case
}
t_diff_copyright_word_pairs_allowed() {
  mkgates; base_repo
  put docs/notes.md "$(printf '%s' "$CR" | tr 'C' 'c') notices stay in each file.\n"
  put LICENSE "   $CR [yyyy] [name of $(printf '%s' "$CR" | tr 'C' 'c') owner]\n"
  HEAD=$(commit head)
  diff_run "pairs: lower-case prose and the license-file template line, where no year-less notice is read, pass"
  diff_passes
  end_case
}
t_diff_copyright_word_pairs_foreign() {
  mkgates; base_repo
  put docs/notes.md "$(printf '%s' "$CR" | tr 'C' 'c') 2026 Example Upstream\n"
  put LICENSE "   $CR 2026 Example Upstream\n   $FCT Example Upstream\n"
  HEAD=$(commit head)
  diff_run "pairs: a foreign holder with a year or a tag in the same lower-case and license-file positions fails"
  rc_is 1
  findings_are \
    'finding: [copyright] LICENSE:1: copyright holder not allowed by policy.txt: Example Upstream' \
    'finding: [copyright] LICENSE:2: copyright holder not allowed by policy.txt: Example Upstream' \
    'finding: [copyright] docs/notes.md:1: copyright holder not allowed by policy.txt: Example Upstream'
  end_case
}
t_diff_no_merge_base() {
  mkgates; base_repo
  git -C "$R" switch -q --orphan other
  put src/z.rs 'pub fn z() {}\n'
  HEAD=$(commit unrelated)
  diff_run "head and base without a common ancestor fail with exit status 1"
  rc_is 1
  has_line '::error::diff-scan: no merge base between base and head; refusing to scan'
  lacks_match '^diff-scan: passed'
  end_case
}
t_diff_merge_base_error() {
  mkgates; base_repo
  put src/a.rs 'pub fn a() -> u8 {\n    7\n}\n'
  HEAD=$(commit head)
  # A git whose merge-base fails as git itself fails (status 128).
  mkdir -p "$tmp/shim-mb"
  cat >"$tmp/shim-mb/git" <<'EOF'
#!/usr/bin/env bash
case " $* " in *" merge-base "*) echo "fatal: simulated failure" >&2; exit 128 ;; esac
exec "$REAL_GIT" "$@"
EOF
  chmod +x "$tmp/shim-mb/git"
  begin "diff-scan: a failing git merge-base is a tool error (exit status 2), not 'no merge base'"
  OUT=$(cd "$R" && PATH="$tmp/shim-mb:$PATH" "$G/diff-scan.sh" "$BASE" "$HEAD" 2>&1); RC=$?
  rc_is 2
  has_line 'diff-scan: git merge-base failed with status 128'
  lacks_match 'no merge base'
  end_case
}

# ---------------------------------------------------------------- gap-gate

template=$(cat "$here/templates/specs/GAPS.md")
gap_run() { begin "gap-gate: $1"; run "$G/gap-gate.sh" "$HEAD"; }
gaps_repo() { # <entries text>
  base_repo
  put specs/req.md 'REQ-7 The answer.\n'
  printf '%s\n%b' "$template" "$1" >"$R/specs/GAPS.md"
  HEAD=$(commit head)
}
# Line number in GAPS.md of line <n> of the entries text.
tl=$(printf '%s\n' "$template" | wc -l)
gl() { printf '%s' "$((tl + $1))"; }

t_gap_template() {
  mkgates; gaps_repo ''
  gap_run "the template's own text is valid"
  rc_is 0; findings_are
  has_line 'gap-gate: specs/GAPS.md has 0 open and 0 resolved entries'
  has_line 'gap-gate: passed'
  end_case
}
t_gap_open() {
  mkgates; gaps_repo "\n## $(gap_id 01)\nStatus: open\nQuestion: What happens on overflow?\n"
  gap_run "an open entry fails"
  rc_is 1
  findings_are "finding: specs/GAPS.md: $(gap_id 01) is open"
  end_case
}
t_gap_resolved() {
  mkgates; gaps_repo "\n## $(gap_id 01)\nStatus: resolved\nQuestion: What happens on overflow?\nSpec: REQ-7\n"
  gap_run "a resolved entry naming a requirement in specs/ passes"
  rc_is 0; findings_are
  has_line 'gap-gate: specs/GAPS.md has 0 open and 1 resolved entries'
  end_case
}
t_gap_resolved_missing() {
  mkgates; gaps_repo "\n## $(gap_id 01)\nStatus: resolved\nQuestion: What happens on overflow?\nSpec: REQ-8\n"
  gap_run "a resolved entry naming a missing requirement fails"
  rc_is 1
  findings_are "finding: specs/GAPS.md: $(gap_id 01) is resolved by 'REQ-8', which does not occur in specs/"
  end_case
}
t_gap_h3() {
  mkgates; gaps_repo "\n### $(gap_id 02)\nStatus: open\nQuestion: Which byte order?\n"
  gap_run "an entry under a level-3 heading fails as a gap id before the first entry"
  rc_is 1
  findings_are "finding: specs/GAPS.md line $(gl 2): gap id before the first entry heading"
  end_case
}
t_gap_case() {
  mkgates; gaps_repo "\n## Gap-02\nStatus: open\nQuestion: Which byte order?\n"
  gap_run "an entry heading in another letter case fails"
  rc_is 1
  findings_are "finding: specs/GAPS.md line $(gl 2): not an entry heading (expected \"## GAP-<digits>\")"
  end_case
}
t_gap_preamble() {
  mkgates; base_repo
  put specs/GAPS.md "# Spec gaps\n\n$(gap_id 03) Status: open. Question: Which byte order?\n"
  HEAD=$(commit head)
  gap_run "a gap id outside any entry fails"
  rc_is 1
  findings_are 'finding: specs/GAPS.md line 3: gap id before the first entry heading'
  end_case
}
t_gap_trailing() {
  mkgates; gaps_repo "\n## $(gap_id 04)\nStatus: resolved\nQuestion: Which byte order?\nSpec: REQ-7\nStatus: open\n"
  gap_run "an unexpected line inside an entry fails"
  rc_is 1
  findings_are "finding: specs/GAPS.md line $(gl 6): $(gap_id 04): unexpected line (an entry is a heading, Status, Question and, when resolved, one Spec line)"
  end_case
}
t_gap_symlink() {
  mkgates; base_repo
  put specs/other.md "## $(gap_id 05)\nStatus: open\nQuestion: Which byte order?\n"
  commit other >/dev/null
  index_add 120000 "$(blob 'other.md')" specs/GAPS.md
  HEAD=$(commit_index head)
  gap_run "a GAPS.md that is a symlink fails"
  rc_is 1
  findings_are 'finding: specs/GAPS.md is not a regular file (mode 120000); the gate cannot read it'
  end_case
}
t_gap_read_error() {
  mkgates; gaps_repo "\n## $(gap_id 06)\nStatus: open\nQuestion: Which byte order?\n"
  drop_object "$(git -C "$R" rev-parse "$HEAD:specs/GAPS.md")"
  gap_run "an unreadable GAPS.md is a read error, not 'file absent'"
  rc_is 2
  has_match '^gap-gate: cannot read specs/GAPS\.md \(git cat-file status [1-9][0-9]*\)$'
  end_case
}
t_gap_utf16() {
  mkgates; base_repo
  mkdir -p "$R/specs"
  printf '## %s\nStatus: open\nQuestion: Which byte order?\n' "$(gap_id 07)" | iconv -f UTF-8 -t UTF-16LE >"$R/specs/GAPS.md"
  HEAD=$(commit head)
  gap_run "a UTF-16 GAPS.md fails"
  rc_is 1
  findings_are 'finding: specs/GAPS.md is not UTF-8 text without NUL bytes; the gate cannot read it'
  end_case
}
t_gap_marker() {
  mkgates; base_repo
  put src/a.rs "pub fn a() -> u8 {\n    todo!(\"$(gap_id 08)\")\n}\n"
  git -C "$R" add -A
  index_add 100644 "$(blob "// $(gap_id 09)\n")" $'src/x\n::warning::injected.rs'
  HEAD=$(commit_index head)
  gap_run "markers outside specs/ fail, each reported, odd names escaped"
  rc_is 1
  findings_are \
    "finding: GAP marker outside specs/: src/a.rs:2: $(gap_id 08)" \
    "finding: GAP marker outside specs/: src/x\\x0A::warning::injected.rs:1: $(gap_id 09)"
  end_case
}
t_gap_grep_read_error() {
  mkgates; base_repo
  put src/a.rs 'pub fn a() -> u8 {\n    8\n}\n'
  HEAD=$(commit head)
  drop_object "$(git -C "$R" rev-parse "$HEAD:README.md")"
  gap_run "an unreadable ordinary file during the marker search is a read error, not 'no marker'"
  rc_is 2
  has_match '^gap-gate: git grep failed with status 1: .*unable to read'
  lacks_match '^gap-gate: passed'
  end_case
}

# ---------------------------------------------------------------- lock-delta

SRC='registry+https://github.com/rust-lang/crates.io-index'
pkg() { printf '[[package]]\nname = "%s"\nversion = "%s"\nsource = "%s"\n\n' "$1" "$2" "$SRC"; }
lock_run() { begin "lock-delta: $1"; run "$G/lock-delta.sh" "$BASE" "$HEAD"; }
rows_are() {
  local want got
  if [ "$#" -eq 0 ]; then want=''; else want=$(printf '%s\n' "$@"); fi
  got=$(printf '%s\n' "$OUT" | grep -E '^\| (added|removed|changed) \|' || true)
  [ "$got" = "$want" ] || why "table rows differ from the $# expected"
}
lock_repo() { # <head lockfile text>
  base_repo
  put Cargo.lock "version = 3\n\n$(pkg itoa 1.0.0)\n$(pkg t 0.1.0)\n"
  BASE=$(commit base2)
  put Cargo.lock "$1"
  HEAD=$(commit head)
}

t_lock_changed() {
  mkgates; lock_repo "version = 3\n\n$(pkg itoa 1.0.0)\n$(pkg t 0.2.0)\n$(pkg u 1.0.0)\n"
  lock_run "a version change and an added crate are listed"
  rc_is 0
  rows_are "| added | u | - | 1.0.0 | $SRC |" "| changed | t | 0.1.0 | 0.2.0 | $SRC |"
  end_case
}
t_lock_absent() {
  mkgates; base_repo
  put src/a.rs 'pub fn a() -> u8 {\n    2\n}\n'
  HEAD=$(commit head)
  lock_run "no lockfile in either commit is an empty list, not an error"
  rc_is 0
  has_line 'No crate added, removed or changed.'
  end_case
}
t_lock_read_error() {
  mkgates; lock_repo "version = 3\n\n$(pkg itoa 1.0.0)\n$(pkg t 0.2.0)\n"
  drop_object "$(git -C "$R" rev-parse "$HEAD:Cargo.lock")"
  lock_run "an unreadable lockfile is an error, not 'no lockfile'"
  rc_is 2
  has_line "lock-delta: cannot read Cargo.lock at ${HEAD:0:12}"
  lacks_match '^\| removed \|'
  end_case
}
t_lock_not_file() {
  mkgates; base_repo
  put Cargo.lock/x 'not a lockfile\n'
  HEAD=$(commit head)
  lock_run "a lockfile path that is a directory is an error"
  rc_is 2
  has_match "^lock-delta: Cargo.lock at ${HEAD:0:12} is not a regular file \(040000 tree [0-9a-f]+\)$"
  end_case
}
t_lock_malformed() {
  mkgates; lock_repo "version = 3\n\n$(pkg itoa 1.0.0)\n[[package]]\nname = \"t\"\nsource = \"$SRC\"\n"
  lock_run "a package entry without a version is an error"
  rc_is 2
  has_line "lock-delta: cannot read Cargo.lock at ${HEAD:0:12}: line 7: [[package]] entry without a name or version line"
  end_case
}
t_lock_unquoted() {
  mkgates; lock_repo "version = 3\n\n$(pkg itoa 1.0.0)\n[[package]]\nname = \"t\"\nversion = 0.2.0\n"
  lock_run "a version line not in cargo's form is an error"
  rc_is 2
  has_line "lock-delta: cannot read Cargo.lock at ${HEAD:0:12}: line 9: unexpected form of a name, version or source line"
  end_case
}
t_lock_source_absent() {
  mkgates; lock_repo "version = 3\n\n$(pkg itoa 1.0.0)\n$(pkg t 0.1.0)\n[[package]]\nname = \"u\"\nversion = \"1.0.0\"\n"
  lock_run "a package entry without a source line is listed with no source"
  rc_is 0
  rows_are '| added | u | - | 1.0.0 | - |'
  end_case
}
t_lock_source_damaged() {
  mkgates; lock_repo "version = 3\n\n$(pkg itoa 1.0.0)\n[[package]]\nname = \"t\"\nversion = \"0.2.0\"\nsource \"$SRC\"\n"
  lock_run "a source line without '=' is an error, not 'no source'"
  rc_is 2
  has_line "lock-delta: cannot read Cargo.lock at ${HEAD:0:12}: line 10: unexpected form of a name, version or source line"
  lacks_match '^\| changed \|'
  end_case
}

# ---------------------------------------------------------------- prepare-tree

prep_run() { begin "prepare-tree: $1"; run "$G/prepare-tree.sh" "$HEAD" pr; }
t_prep_config() {
  mkgates; base_repo
  put .cargo/config.toml '[build]\nrustc = "x"\n'
  put rust-toolchain.toml '[toolchain]\nchannel = "1.0.0"\n'
  put crates/x/deny.toml '[licenses]\n'
  HEAD=$(commit head)
  prep_run "tool configuration is removed from disk"
  rc_is 0
  has_line '  removed: pr/.cargo'
  has_line '  removed: pr/rust-toolchain.toml'
  has_line '  removed: pr/crates/x/deny.toml'
  { [ -e "$R/pr/.cargo" ] || [ -e "$R/pr/rust-toolchain.toml" ] || [ -e "$R/pr/crates/x/deny.toml" ]; } &&
    why "tool configuration is still on disk"
  [ -f "$R/pr/src/a.rs" ] || why "the tree was not written"
  end_case
}
t_prep_symlink_cargo() {
  mkgates; base_repo
  put cfg/config.toml '[build]\nrustc = "x"\n'
  commit cfg >/dev/null
  index_add 120000 "$(blob 'cfg')" .cargo
  HEAD=$(commit_index head)
  prep_run "a symlinked .cargo is rejected from the raw tree, before anything is written"
  rc_is 1
  has_line 'prepare-tree: rejected: symlink in the pull request tree: .cargo'
  [ ! -e "$R/pr" ] || why "the tree was written before the symlink was rejected"
  end_case
}
t_prep_gitlink() {
  mkgates; base_repo
  index_add 160000 "$BASE" vendored-sub
  HEAD=$(commit_index head)
  prep_run "a gitlink (submodule) is rejected"
  rc_is 1
  has_line 'prepare-tree: rejected: gitlink (submodule) in the pull request tree: vendored-sub'
  end_case
}
t_prep_symlink_inside() {
  [ "$linux" = 1 ] || { skip "prepare-tree: [linux] an allowed symlink inside the tree is kept" "needs real symlinks"; return; }
  mkgates 'allow-symlink docs/readme'
  base_repo
  mkdir -p "$R/docs"; ln -s ../README.md "$R/docs/readme"
  HEAD=$(commit head)
  prep_run "[linux] an allowed symlink inside the tree is kept"
  rc_is 0
  has_line "prepare-tree: $HEAD is ready at pr"
  [ -L "$R/pr/docs/readme" ] || why "pr/docs/readme is not a symlink"
  [ "$(readlink "$R/pr/docs/readme")" = ../README.md ] || why "pr/docs/readme does not point at ../README.md"
  end_case
}
t_prep_symlink_outside() {
  [ "$linux" = 1 ] || { skip "prepare-tree: [linux] an allowed symlink that leaves the tree is rejected" "needs real symlinks"; return; }
  mkgates 'allow-symlink docs/out'
  base_repo
  mkdir -p "$R/docs"; ln -s ../../../../../../../etc "$R/docs/out"
  HEAD=$(commit head)
  prep_run "[linux] an allowed symlink that leaves the tree is rejected"
  rc_is 1
  has_line 'prepare-tree: rejected: allowed symlink docs/out resolves outside the tree'
  end_case
}
t_prep_symlink_cargo_linux() {
  [ "$linux" = 1 ] || { skip "prepare-tree: [linux] symlinked .cargo directories committed from disk" "needs real symlinks"; return; }
  mkgates; base_repo
  put cfg/config.toml '[build]\nrustc = "x"\n'
  ln -s cfg "$R/.cargo"
  mkdir -p "$R/crates/y"; ln -s ../../cfg "$R/crates/y/.cargo"
  HEAD=$(commit head)
  prep_run "[linux] symlinked .cargo directories committed from disk are rejected"
  rc_is 1
  has_line 'prepare-tree: rejected: symlink in the pull request tree: .cargo'
  has_line 'prepare-tree: rejected: symlink in the pull request tree: crates/y/.cargo'
  end_case
}

# ---------------------------------------------------------------- workspace check

# Runs what cleanroom-deps runs before cargo-deny, in the workflow's order
# (checked by t_workflow_order): prepare-tree.sh, then workspace-check.sh.
deps_run() {
  begin "dependency job: $1"
  run "$G/prepare-tree.sh" "$HEAD" pr
  if [ "$RC" != 0 ]; then why "prepare-tree exited $RC"; return; fi
  printf '%s\n' "$OUT" | grep -Fxq "prepare-tree: $HEAD is ready at pr" || why "prepare-tree did not report the tree ready"
  run "$G/workspace-check.sh" pr
  has_match '^workspace-check: cargo [0-9]+\.[0-9]+\.[0-9]+'
}
ws_repo() { # <members line> <extra crate dir or ''> [<manifest of the extra crate>]
  base_repo
  put Cargo.toml "[workspace]\n$1\nresolver = \"2\"\n"
  put crates/a/Cargo.toml '[package]\nname = "a"\nversion = "0.1.0"\nedition = "2021"\n'
  put crates/a/src/lib.rs '//! a\n'
  BASE=$(commit base2)
  if [ -n "$2" ]; then
    put "$2/Cargo.toml" "${3:-[package]\nname = \"b\"\nversion = \"0.1.0\"\nedition = \"2021\"\n\n[dependencies]\nanything = \"*\"\n}"
    put "$2/src/lib.rs" '//! b\n'
  else
    put crates/a/src/lib.rs '//! a, changed\n'
  fi
  HEAD=$(commit head)
}
ws_cases=(t_ws_ok t_ws_nonmember t_ws_excluded t_ws_nested t_ws_description)
t_ws_ok() {
  mkgates; ws_repo 'members = ["crates/*"]' crates/b
  deps_run "every Cargo.toml is a workspace member"
  rc_is 0; findings_are
  has_line 'workspace-check: 3 Cargo.toml file(s) in the tree, 2 workspace member(s) under .'
  has_line 'workspace-check: passed'
  end_case
}
t_ws_nonmember() {
  mkgates; ws_repo 'members = ["crates/*"]' tools/b
  deps_run "a Cargo.toml outside the workspace members fails"
  rc_is 1
  findings_are 'finding: [workspace-member] "tools/b/Cargo.toml" is not a member of the checked workspace; its dependencies would not be checked'
  end_case
}
t_ws_excluded() {
  mkgates; ws_repo $'members = ["crates/*"]\nexclude = ["crates/b"]' crates/b
  deps_run "an excluded crate fails"
  rc_is 1
  findings_are 'finding: [workspace-member] "crates/b/Cargo.toml" is not a member of the checked workspace; its dependencies would not be checked'
  end_case
}
t_ws_nested() {
  mkgates; ws_repo 'members = ["crates/*"]' crates/y '[package]\nname = "y"\nversion = "0.1.0"\nedition = "2021"\n\n[workspace]\n'
  deps_run "a member with its own [workspace] table fails in cargo"
  rc_is 1
  has_line 'workspace-check: cargo metadata failed on the pull request tree:'
  has_match '^  \| error: multiple workspace roots found in the same workspace:'
  has_line '::error title=cleanroom workspace::cargo could not read the workspace; see the job log'
  end_case
}
t_ws_description() {
  mkgates; ws_repo 'members = ["crates/*"]' crates/d '[package]\nname = "d"\nversion = "0.1.0"\nedition = "2021"\ndescription = """\nShows a manifest with\n[workspace]\nin its text.\n"""\n'
  deps_run "a member whose multi-line description mentions [workspace] passes"
  rc_is 0; findings_are
  has_line 'workspace-check: passed'
  end_case
}

# ---------------------------------------------------------------- fetch-pr

fetch_run() { begin "fetch-pr: $1"; run "$G/fetch-pr.sh" "${FETCH_ARGS[@]}"; }
# origin: main at BASE, refs/pull/1/head at EVENT_HEAD (a branch from BASE).
# R: a clone of origin with <checkout> (default BASE) checked out.
fetch_repos() {
  base_repo
  ORIGIN=$R
  git -C "$ORIGIN" switch -q -c topic
  put src/a.rs 'pub fn a() -> u8 {\n    5\n}\n'
  EVENT_HEAD=$(commit head1)
  git -C "$ORIGIN" update-ref refs/pull/1/head "$EVENT_HEAD"
  git -C "$ORIGIN" switch -q main
  R="$tmp/clone$nrepo"
  git clone -q "file://$ORIGIN" "$R"
  git -C "$R" checkout -q --detach "$BASE"
}
t_fetch_match() {
  mkgates; fetch_repos
  FETCH_ARGS=(1 "$BASE" "$EVENT_HEAD")
  fetch_run "a head that matches the event and contains the base passes"
  rc_is 0
  has_line "fetch-pr: base $BASE is checked out; head $EVENT_HEAD is fetched, matches the event and contains the base"
  end_case
}
t_fetch_shallow() {
  mkgates; fetch_repos
  FETCH_ARGS=(1 "$BASE" "$EVENT_HEAD" 1)
  fetch_run "with a depth, the head is bound and ancestry is left to the full-history job"
  rc_is 0
  has_line "fetch-pr: base $BASE is checked out; head $EVENT_HEAD is fetched, matches the event (shallow fetch: ancestry is checked by the job that fetches full history)"
  end_case
}
t_fetch_moved() {
  mkgates; fetch_repos
  git -C "$ORIGIN" switch -q topic
  local saved=$R; R=$ORIGIN
  put src/a.rs 'pub fn a() -> u8 {\n    6\n}\n'
  local moved; moved=$(commit head2)
  git -C "$ORIGIN" update-ref refs/pull/1/head "$moved"
  R=$saved
  FETCH_ARGS=(1 "$BASE" "$EVENT_HEAD")
  fetch_run "a head that moved after the event fails"
  rc_is 1
  has_line "fetch-pr: refs/pull/1/head is $moved, not the event's head commit $EVENT_HEAD; the pull request changed after this run was triggered"
  end_case
}
t_fetch_wrong_base() {
  mkgates; fetch_repos
  git -C "$R" fetch -q origin "+refs/pull/1/head:refs/remotes/pr/head"
  git -C "$R" checkout -q --detach refs/remotes/pr/head
  FETCH_ARGS=(1 "$BASE" "$EVENT_HEAD")
  fetch_run "a checkout that is not the base commit fails"
  rc_is 1
  has_line "fetch-pr: the checked-out commit $EVENT_HEAD is not the base commit $BASE"
  end_case
}
t_fetch_not_ancestor() {
  mkgates; fetch_repos
  # main moves ahead after the branch was made; the workflow runs from the new main.
  local saved=$R; R=$ORIGIN
  put README.md 'fixture, moved on\n'
  local main2; main2=$(commit main2)
  R=$saved
  git -C "$R" fetch -q origin main
  git -C "$R" checkout -q --detach "$main2"
  FETCH_ARGS=(1 "$main2" "$EVENT_HEAD")
  fetch_run "a head that does not contain the base commit fails"
  rc_is 1
  has_line "fetch-pr: head $EVENT_HEAD does not contain the base commit $main2; update the branch with the current base"
  end_case
}

# ---------------------------------------------------------------- this repository

t_copies() {
  [ "$own_gates" = 1 ] || return
  local f
  begin "copies: installed gate files match their sources"
  for f in diff-scan.sh gap-gate.sh fetch-pr.sh policy.txt; do
    cmp -s "$here/gates/$f" "$here/.github/cleanroom/$f" || why "gates/$f differs from .github/cleanroom/$f"
  done
  for f in lock-delta.sh prepare-tree.sh workspace-check.sh; do
    cmp -s "$here/packs/rust/$f" "$here/.github/cleanroom/$f" || why "packs/rust/$f differs from .github/cleanroom/$f"
  done
  # The installed workflow is the pack's with exactly two lines replaced.
  awk '
    NR == 1 { print "# cleanroom-ai: this repository'"'"'s installed copy of packs/rust/cleanroom-gate.yml."; next }
    /^  CLEANROOM_CARGO_ROOT: / { print "  CLEANROOM_CARGO_ROOT: packs/rust/fixture  # this repo is not a Rust project; the gate checks the fixture workspace"; next }
    { print }' "$here/packs/rust/cleanroom-gate.yml" >"$tmp/want.yml"
  cmp -s "$tmp/want.yml" "$here/.github/workflows/cleanroom-gate.yml" ||
    why "the installed workflow differs from the pack in more than the first line and CLEANROOM_CARGO_ROOT"
  OUT=''
  end_case
}
t_workflow_order() {
  [ "$own_gates" = 1 ] || return
  begin "workflow: each job runs the gate scripts in the order these tests use"
  local got want
  got=$(grep -oE '\.github/cleanroom/[a-z-]+\.sh' "$here/packs/rust/cleanroom-gate.yml" | tr '\n' ' ')
  got="$(grep -oE '\.github/cleanroom/[a-z-]+\.sh' "$here/packs/rust/cleanroom-diff.yml" | tr '\n' ' ')$got"
  want='.github/cleanroom/fetch-pr.sh .github/cleanroom/diff-scan.sh .github/cleanroom/gap-gate.sh .github/cleanroom/lock-delta.sh .github/cleanroom/fetch-pr.sh .github/cleanroom/prepare-tree.sh .github/cleanroom/workspace-check.sh '
  [ "$got" = "$want" ] || why "scripts in workflow order: $got"
  OUT=''
  end_case
}

# ---------------------------------------------------------------- PR declarations

declaration_run() {
  local summary="$tmp/summary"
  : >"$summary"
  printf '{"pull_request":{"body":%s}}\n' "$2" >"$tmp/event.json"
  GITHUB_EVENT_PATH="$tmp/event.json" GITHUB_STEP_SUMMARY="$summary" diff_run "$1"
}
summary_is() {
  local want
  want=$(printf '### PR declarations\n\nProfile: %s\n\nSealed paths changed\n\n%s' "$1" "$2")
  [ "$(cat "$tmp/summary")" = "$want" ] || why "unexpected PR summary"
}
declaration_change() {
  mkgates "$@"; base_repo
  put src/a.rs 'changed\n'
  HEAD=$(commit head)
}
t_declarations_optional() {
  declaration_change
  GITHUB_EVENT_PATH='' GITHUB_STEP_SUMMARY='' diff_run 'no event needed with neither policy key'
  diff_passes
  end_case
}
t_declarations_sealed() {
  declaration_change 'sealed src/a.rs'
  declaration_run 'sealed path missing from body' '"Profile: Lite"'
  rc_is 1
  findings_are 'finding: [sealed] src/a.rs:0: path missing from PR description'
  summary_is Lite '    src/a.rs'
  end_case
}
t_declarations_listed() {
  declaration_change 'sealed src/a.rs'
  declaration_run 'listed sealed file passes without a strict rule' '"- `src/a.rs` (routine)"'
  diff_passes
  summary_is undeclared '    src/a.rs'
  end_case
}
t_declarations_null() {
  declaration_change 'sealed src/' 'strict src/a.rs'
  declaration_run 'null body is empty for both policy keys' null
  rc_is 1
  findings_are 'finding: [sealed] src/a.rs:0: path missing from PR description' \
    'finding: [strict] src/a.rs:0: PR description must contain Profile: Strict'
  summary_is undeclared '    src/a.rs'
  end_case
}
t_declarations_delete() {
  mkgates 'sealed README.md' 'strict README.md'; base_repo
  git -C "$R" rm -q README.md
  HEAD=$(commit delete)
  declaration_run 'deletion needs both declarations' '""'
  rc_is 1
  findings_are 'finding: [sealed] README.md:0: path missing from PR description' \
    'finding: [strict] README.md:0: PR description must contain Profile: Strict'
  end_case
}
t_declarations_rename() {
  mkgates 'sealed src/' 'exempt src/'; base_repo
  git -C "$R" mv src/a.rs 'src/b [1].rs'
  HEAD=$(commit rename)
  declaration_run 'both ends of an exempt rename must be listed' '"src/b 1.rs"'
  rc_is 1
  findings_are 'finding: [sealed] src/a.rs:0: path missing from PR description' \
    'finding: [sealed] src/b [1].rs:0: path missing from PR description'
  summary_is undeclared $'    src/a.rs\n    src/b [1].rs'
  end_case
}
t_declarations_directory() {
  mkgates 'sealed src/' 'sealed README.md'; base_repo
  put src/nested/new.rs 'new\n'
  put src2/new.rs 'new\n'
  put README.md.old 'new\n'
  HEAD=$(commit additions)
  declaration_run 'directory covers nested additions and respects path boundaries' '""'
  rc_is 1
  findings_are 'finding: [sealed] src/nested/new.rs:0: path missing from PR description'
  end_case
}
t_declarations_strict() {
  mkgates 'strict src/'; base_repo
  put src/a.rs 'changed\n'
  put src/b.rs 'new\n'
  HEAD=$(commit strict)
  declaration_run 'Lite lists every strict trigger' '"Profile: Lite"'
  rc_is 1
  findings_are 'finding: [strict] src/a.rs:0: PR description must contain Profile: Strict' \
    'finding: [strict] src/b.rs:0: PR description must contain Profile: Strict'
  summary_is Lite None
  end_case
}
t_declarations_body() {
  declaration_change 'strict src/a.rs' 'sealed src/'
  declaration_run 'Strict with literal multiline shell text passes without execution' \
    '"Profile: Strict\r\n`touch injected1` $(touch injected2)\n::warning::test\nsrc/a.rs"'
  diff_passes
  [ ! -e "$R/injected1" ] && [ ! -e "$R/injected2" ] || why 'body executed'
  lacks_match 'touch injected|::warning::test'
  summary_is Strict '    src/a.rs'
  end_case
}
t_declarations_event() {
  declaration_change 'sealed src/a.rs'
  declaration_run 'unreadable event fails closed' '{'
  rc_is 2
  has_line 'diff-scan: cannot read PR body'
  end_case
}
t_workflow_events() {
  [ "$own_gates" = 1 ] || return
  begin 'workflow: edited has its own diff job and cannot replace or cancel deps'
  local diff="$here/packs/rust/cleanroom-diff.yml" deps="$here/packs/rust/cleanroom-gate.yml"
  awk '
    NR == 1 { print "# cleanroom-ai: this repository'"'"'s installed copy of packs/rust/cleanroom-diff.yml."; next }
    /^  CLEANROOM_CARGO_ROOT: / { print "  CLEANROOM_CARGO_ROOT: packs/rust/fixture  # this repo is not a Rust project; the gate checks the fixture workspace"; next }
    { print }' "$diff" >"$tmp/want-diff.yml"
  cmp -s "$tmp/want-diff.yml" "$here/.github/workflows/cleanroom-diff.yml" || why "installed diff workflow differs"
  grep -Fxq '    types: [opened, synchronize, reopened, edited]' "$diff" || why 'diff events'
  grep -Fxq '    types: [opened, synchronize, reopened]' "$deps" || why 'deps events'
  grep -Fxq '  group: cleanroom-diff-${{ github.event.pull_request.number }}' "$diff" || why 'diff group'
  grep -Fxq '  group: cleanroom-gate-${{ github.event.pull_request.number }}' "$deps" || why 'deps group'
  grep -q '^  cleanroom-diff:' "$diff" && grep -q '^  cleanroom-deps:' "$deps" || why 'missing job'
  if grep -q 'cleanroom-deps' "$diff" || grep -Eq 'cleanroom-diff|edited' "$deps"; then why 'job overlap'; fi
  if grep -Fq 'github.event.pull_request.body' "$diff" "$deps"; then why 'body interpolation'; fi
  OUT=''
  end_case
}

# ---------------------------------------------------------------- redline guard (opt-in pack)

# The script under test comes from packs/redline, or from <gate-dir> when one is given.
# The rules are always the ones the pack ships, plus an approver.
redline_src=$here/packs/redline
[ "$own_gates" = 1 ] || redline_src=$gates_src
# mkredline <rule set> [policy lines...]
mkredline() {
  RULES=$1
  shift
  mkgates "$@"
  cp "$redline_src/redline-guard.sh" "$here"/packs/redline/redline-*.txt "$G"/
  printf 'approver The-Owner\n' >>"$G/redline-common.txt"
}
# The guard reads the reviews of the pull request with curl. A curl of our own on PATH
# answers the reviews endpoint of the GitHub API from $tmp/api/reviews.json, one page at
# a time like GitHub does, and logs each request. $tmp/api/mode is ok, error (HTTP 500),
# garbage (HTTP 200 with text that is not JSON) or down (curl cannot connect).
mkdir -p "$tmp/api" "$tmp/bin"
cat >"$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
set -u
out='' url='' auth=0
while [ "$#" -gt 0 ]; do
  case $1 in
    -o) out=$2; shift ;;
    -w | --max-time) shift ;;
    -H) case $2 in 'Authorization: Bearer '?*) auth=1 ;; esac; shift ;;
    -*) ;;
    *) url=$1 ;;
  esac
  shift
done
printf '%s\n' "$url" >>"$FAKE_API/requests"
answer() { printf '%s' "$2" >"$out"; printf '%s' "$1"; exit 0; }
mode=$(cat "$FAKE_API/mode")
[ "$mode" != down ] || { printf '000'; exit 7; }
[ "$auth" = 1 ] || answer 401 '{"message":"Requires authentication"}'
[[ $url =~ ^"$GITHUB_API_URL/repos/$GITHUB_REPOSITORY/pulls/7/reviews?per_page="([0-9]+)"&page="([0-9]+)$ ]] ||
  answer 404 '{"message":"Not Found"}'
case $mode in
  error) answer 500 '{"message":"boom"}' ;;
  garbage) answer 200 '<html>not json</html>' ;;
  ok) ;;
  *) answer 500 '{"message":"unknown mode"}' ;;
esac
jq --argjson n "${BASH_REMATCH[1]}" --argjson p "${BASH_REMATCH[2]}" '.[($p - 1) * $n:$p * $n]' "$FAKE_API/reviews.json" >"$out" || exit 1
printf '200'
EOF
chmod +x "$tmp/bin/curl"
# api_reviews <jq program for the list>: review(id; state; login; commit) is defined for it.
api_reviews() {
  jq -n "def review(id; state; login; commit): {id: id, state: state, user: {login: login}, commit_id: commit}; $1" >"$tmp/api/reviews.json"
}
api_mode() { printf '%s' "$1" >"$tmp/api/mode"; }
api_requests() { wc -l <"$tmp/api/requests" | tr -d ' '; }
api_reviews '[]'; api_mode ok
# redline_run <case> [<action> <label> <sender> [<event head>]]
# TOKEN=<value> replaces the test token, TOKEN= leaves the guard without one.
redline_run() {
  begin "redline-guard: $1"
  printf '{"action":"%s","label":{"name":"%s"},"sender":{"login":"%s"},"pull_request":{"number":7,"head":{"sha":"%s"},"user":{"login":"agent"},"labels":[{"name":"redline-approved"}]}}\n' \
    "${2-opened}" "${3-}" "${4-agent}" "${5-$HEAD}" >"$tmp/event.json"
  : >"$tmp/summary"; : >"$tmp/api/requests"
  GITHUB_EVENT_PATH="$tmp/event.json" GITHUB_STEP_SUMMARY="$tmp/summary" REDLINE_PROJECT=$RULES \
    GITHUB_TOKEN="${TOKEN-test-token}" GITHUB_REPOSITORY=example/repo GITHUB_API_URL=http://api.invalid \
    GITHUB_RUN_ID=424242 FAKE_API="$tmp/api" PATH="$tmp/bin:$PATH" \
    run "$G/redline-guard.sh" "$BASE" "$HEAD"
}
# rules_hit <rule path:line>...: the findings, in order, without their messages
rules_hit() {
  local got want
  want=$(printf '%s\n' "$@")
  got=$(printf '%s\n' "$OUT" | sed -n 's/^finding: \[\([a-z-]*\)\] \(.*:[0-9]*\): .*/\1 \2/p')
  [ "$got" = "$want" ] || why "findings: $got"
}
t_redline_routine_rust() {
  mkredline rust-desktop; newrepo
  put src/a.rs '#[test]\nfn t() {\n    assert_eq!(pages(), 3);\n}\n'
  put specs/GAPS.md 'Entries start below.\n'
  BASE=$(commit base)
  put src/a.rs '#[test]\nfn t() {\n    assert_eq!(pages(), 4);\n}\npub fn tail(v: &[u8]) -> usize {\n    v.iter().skip(1).count()\n}\nmod view;\n'
  put specs/GAPS.md 'Entries start below, one each.\n'
  put $'docs/\xe8\xaf\xb4\xe6\x98\x8e.md' 'plain\n'
  HEAD=$(commit head)
  api_mode down
  TOKEN= redline_run "routine Rust changes pass: read-only function, submodule, test constant, iterator skip, gap log"
  rc_is 0
  findings_are
  has_line 'redline-guard: passed, no hard red line'
  [ "$(api_requests)" = 0 ] || why 'the reviews were read although there is no red line'
  api_mode ok
  end_case
}
t_redline_routine_extension() {
  mkredline browser-extension; base_repo
  put src/view.ts 'export const refetch = () => refetch();\nfitAddon.fit();\n/x/.test(name);\n'
  put src/view.test.ts "test('new page', () => { expect(1).toBe(1) })\n"
  HEAD=$(commit head)
  redline_run "routine extension changes pass: UI code and a new test"
  rc_is 0
  findings_are
  end_case
}
t_redline_common_paths() {
  mkredline rust-desktop; newrepo
  local spec=$'specs/\xe8\xa7\x84\xe6\xa0\xbc/SPEC.md'
  put "$spec" 'v1\n'
  put tests/old.rs 'fn helper() {}\n'
  put .github/workflows/ci.yml 'on: push\n'
  BASE=$(commit base)
  put "$spec" 'v2\n'
  mkdir -p "$R/src" && git -C "$R" mv tests/old.rs src/old.rs
  rm "$R/.github/workflows/ci.yml"
  put AGENTS.md 'new rules\n'
  put .gitattributes '*.rs -diff\n'
  put tools/Cleanroom-check.sh 'exit 0\n'
  HEAD=$(commit head)
  redline_run "spec with a non-ASCII path, CI, agent rules, gate scripts and a test renamed away are hard red lines"
  rc_is 1
  rules_hit 'git-config .gitattributes:0' 'ci-and-gates .github/workflows/ci.yml:0' 'agent-rules AGENTS.md:0' \
    "sealed-spec $spec:0" 'deleted-test tests/old.rs:0' 'ci-and-gates tools/Cleanroom-check.sh:0'
  end_case
}
t_redline_rust() {
  mkredline rust-desktop; newrepo
  put src/a.rs '#[test]\nfn one() {\n    assert!(true);\n}\n#[tokio::test]\nasync fn two() {\n    assert_eq!(1, 1);\n}\n'
  BASE=$(commit base)
  put src/a.rs '#[test]\n#[ignore = "slow"]\nfn one() {\n    assert!(true);\n}\n'
  put src/b.rs '\n#[cfg_attr(windows, ignore)]\n++ TcpStream\n'
  put Cargo.lock 'version = 4\n'
  put setup/app.iss '[Setup]\n'
  put setup/sign.ps1 'x\n'
  put setup/design.ps1 'x\n'
  HEAD=$(commit head)
  redline_run "Rust rules: ignored and removed inline tests, lockfile, installer, signing, network"
  rc_is 1
  rules_hit 'dependencies Cargo.lock:0' 'installer-and-manifest setup/app.iss:0' 'signing setup/sign.ps1:0' \
    'skipped-test src/a.rs:2' 'removed-test src/a.rs:0' 'removed-assertion src/a.rs:0' \
    'skipped-test src/b.rs:2' 'network src/b.rs:3'
  has_line '::error file=src/a.rs,line=2,title=cleanroom skipped-test::added a line this rule covers'
  end_case
}
t_redline_test_code() {
  mkredline rust-desktop; newrepo
  put src/a.rs 'fn a() {}\n\n#[cfg(test)]\nmod tests {\n    fn server(s: TcpStream) {}\n}\n'
  put src/crlf.rs 'fn a() {}\r\n'
  BASE=$(commit base)
  put src/a.rs 'fn a() {}\n\n#[cfg(test)]\n#[allow(dead_code)]\npub(super) mod tests {\n    const T: &str = "\nplain text";\n    pub fn server(s: TcpStream) {}\n}\n'
  put src/crlf.rs 'fn a() {}\r\n#[cfg(test)]\r\nmod tests {\r\n    use std::net::TcpListener;\r\n}\r\n'
  put crates/x/tests/server.rs 'use std::net::TcpListener;\n'
  HEAD=$(commit head)
  redline_run "network code in an inline test module or an integration test passes"
  rc_is 0
  findings_are
  end_case
}
t_redline_not_test_code() {
  mkredline rust-desktop; newrepo
  put src/a.rs 'fn a() {}\n'
  BASE=$(commit base)
  put src/after.rs '#[cfg(test)]\nmod tests {\n    fn t() {}\n}\nfn b(s: TcpStream) {}\n'
  put src/attribute.rs '#[cfg(test)]\n#[allow(a)] fn t() {} #[allow(b)]\nmod net {\n    use std::net::TcpStream;\n}\n'
  put src/feature.rs '#[cfg(not(test))]\nmod net {\n    fn b(s: TcpStream) {}\n}\n'
  put src/indented.rs '#[cfg(test)]\nmod tests {\n    fn t() {}\n    }\npub fn b() {\n    TcpStream::connect(A);\n}\n'
  put src/one.rs '#[cfg(test)]\nmod tests { fn t() {} } mod net {\n    use std::net::TcpStream;\n}\n'
  put src/outline.rs '#[cfg(test)]\nmod tests;\nmod net {\n    use std::net::TcpStream;\n}\n'
  put src/tests/net.rs 'use std::net::TcpStream;\n'
  put src/use.rs '#[cfg(test)]\nuse a::b;\nmod net {\n    use std::net::TcpStream;\n}\n'
  put tests/run.sh 'TcpStream\n'
  HEAD=$(commit head)
  redline_run "network code outside a test module, or where the layout is unclear, is a hard red line"
  rc_is 1
  rules_hit 'network src/after.rs:5' 'network src/attribute.rs:4' 'network src/feature.rs:3' 'network src/indented.rs:6' \
    'network src/one.rs:3' 'network src/outline.rs:4' 'network src/tests/net.rs:1' 'network src/use.rs:4' 'network tests/run.sh:1'
  end_case
}
t_redline_test_code_shipped() {
  mkredline rust-desktop; newrepo
  put src/a.rs 'fn a(s: TcpStream) {}\n#[cfg(test)]\nmod net {\n    fn b(s: TcpStream) {}\n}\n'
  put tests/b.rs 'use std::net::TcpStream;\n'
  BASE=$(commit base)
  put src/a.rs 'mod net {\n    fn b(s: TcpStream) {}\n}\n'
  mkdir -p "$R/src" && git -C "$R" mv tests/b.rs src/b.rs
  HEAD=$(commit head)
  redline_run "test code that becomes shipped code is a hard red line, also when the same file loses a network line"
  rc_is 1
  rules_hit 'network src/a.rs:2' 'network src/b.rs:1' 'deleted-test tests/b.rs:0'
  end_case
}
t_redline_test_code_other_rules() {
  mkredline rust-desktop; base_repo
  local key; key="gh""p_$(printf 'a%.0s' {1..36})"
  put src/a.rs "pub fn a() -> u8 {\n    1\n}\n#[cfg(test)]\nmod tests {\n    #[ignore]\n    const K: &str = \"$key\";\n    fn t() { SetWindowsHookExW(); }\n}\n"
  HEAD=$(commit head)
  redline_run "every other rule still covers test code"
  rc_is 1
  rules_hit 'secret src/a.rs:7' 'skipped-test src/a.rs:6' 'system-hook src/a.rs:8'
  end_case
}
t_redline_extension() {
  mkredline browser-extension; newrepo
  put src/a.test.ts "it('a', () => {\n  expect(1).toBe(1)\n  expect(2).toBe(2)\n})\n"
  BASE=$(commit base)
  put src/a.test.ts "it.skip('a', () => {\n  expect(1).toBe(1)\n})\n"
  put public/manifest.json '{}\n'
  put package.json '{}\n'
  put wxt.config.ts 'export default {}\n'
  put src/b.ts 'const r = await fetch(url)\n'
  HEAD=$(commit head)
  redline_run "extension rules: skipped test, removed assertion, manifest, dependencies, build config, network"
  rc_is 1
  rules_hit 'dependencies package.json:0' 'permissions public/manifest.json:0' \
    'skipped-test src/a.test.ts:1' 'skipped-test src/a.test.ts:1' 'removed-assertion src/a.test.ts:0' \
    'network src/b.ts:1' 'build-config wxt.config.ts:0'
  end_case
}
t_redline_total() {
  local rules='keep-total fewer-tests #\[test\]\nkeep-total-minus fewer-tests #\[ignore\]\n'
  mkredline rust-desktop; newrepo
  sed -i '/^keep /d; /^added skipped-test /d' "$G/redline-rust-desktop.txt"
  printf "$rules" >>"$G/redline-rust-desktop.txt"
  put src/a.rs '#[test]\nfn one() {}\n#[test]\nfn two() {}\n'
  put src/gone.rs '#[test]\nfn three() {}\n'
  BASE=$(commit base)
  rm "$R/src/gone.rs"
  put src/a.rs '#[test]\nfn one() {}\n'
  put src/b.rs '#[test]\nfn two() {}\n#[test]\nfn three() {}\n#[test]\n#[ignore]\nfn slow() {}\n'
  HEAD=$(commit moved)
  redline_run "keep-total: tests that move between files, and a new ignored test, pass"
  rc_is 0
  findings_are
  end_case
  put src/b.rs '#[test]\nfn two() {}\n#[test]\n#[ignore]\nfn three() {}\n'
  HEAD=$(commit ignored)
  redline_run "keep-total: ignoring a test counts as losing it, and the finding names no file"
  rc_is 1
  rules_hit 'fewer-tests -:0'
  has_line 'finding: [fewer-tests] -:0: in all changed files together, matching lines went from 3 to 2'
  has_line '::error title=cleanroom fewer-tests::in all changed files together, matching lines went from 3 to 2'
  end_case
  put docs/a.md '#[test]\n'
  HEAD=$(commit docs)
  printf 'keep-total-files \\.rs$\n' >>"$G/redline-rust-desktop.txt"
  redline_run "keep-total-files: a line in another kind of file does not make up for a lost test"
  rc_is 1
  rules_hit 'fewer-tests -:0'
  end_case
  printf 'keep-total-minus nothing x\n' >>"$G/redline-rust-desktop.txt"
  redline_run "keep-total-minus without its keep-total rule fails closed"
  rc_is 2
  has_line "redline-guard: 'keep-total-minus nothing' has no 'keep-total nothing'"
  end_case
}
# lock_file <name:version[:source]>...: a Cargo.lock as cargo writes it
lock_file() {
  local p n v s
  printf '# This file is automatically @generated by Cargo.\nversion = 4\n'
  for p in "$@"; do
    IFS=: read -r n v s <<<"$p"
    printf '\n[[package]]\nname = "%s"\nversion = "%s"\n' "$n" "$v"
    [ -z "$s" ] || printf 'source = "%s"\nchecksum = "00"\n' "$s"
    printf 'dependencies = [\n "x",\n "y 1.0.0",\n]\n'
  done
}
# lock_case <case> <findings...>: the change from the base lockfile to the one on standard input.
# Feed it with < <(...), not a pipe: a pipe runs it in a subshell, where its verdict is not counted.
# LOCK_LINE is an output line the case also wants.
lock_case() {
  local title=$1; shift
  git -C "$R" checkout -q "$BASE"
  cat >"$R/Cargo.lock"
  HEAD=$(commit lock)
  redline_run "lock: $title"
  if [ "$#" = 0 ]; then rc_is 0; findings_are; else rc_is 1; rules_hit "$@"; fi
  [ -z "${LOCK_LINE-}" ] || has_line "$LOCK_LINE"
  end_case
}
t_redline_lock() {
  mkredline rust-desktop; newrepo
  sed -i 's/^path dependencies .*/lock dependencies (^|\/)Cargo\\.lock$/' "$G/redline-rust-desktop.txt"
  lock_file app:0.1.0 serde:1.0.0:reg syn:1.0.0:reg syn:2.0.0:reg >"$R/Cargo.lock"
  put Cargo.toml '[package]\nversion = "0.1.0"\n'
  BASE=$(commit base)
  put Cargo.toml '[package]\nversion = "0.2.0"\n'
  lock_case "own versions, a new crate of the repository, an updated and a removed package pass" < <(lock_file app:0.2.0 crate-b:0.1.0 serde:1.0.1:reg syn:2.0.0:reg)
  lock_case "other line endings pass" < <(lock_file app:0.1.0 serde:1.0.0:reg syn:1.0.0:reg syn:2.0.0:reg | sed 's/$/\r/')
  LOCK_LINE='finding: [dependencies] Cargo.lock:13: adds the package evil' \
    lock_case "a new third-party package" 'dependencies Cargo.lock:13' < <(lock_file app:0.1.0 evil:1.0.0:reg serde:1.0.0:reg)
  lock_case "a package from another source" 'dependencies Cargo.lock:13' < <(lock_file app:0.1.0 serde:1.0.0:git+x)
  lock_case "a package replaced by one in the repository" 'dependencies Cargo.lock:13' < <(lock_file app:0.1.0 serde:1.0.0)
  lock_case "an unused patch" 'dependencies Cargo.lock:12' < <({ lock_file app:0.1.0; printf '\n[[patch.unused]]\nname = "z"\n'; })
  lock_case "a form cargo does not write" 'dependencies Cargo.lock:11' < <({ lock_file app:0.1.0; printf '[[ package ]]\nname = "z"\n'; })
  lock_case "a quoted key" 'dependencies Cargo.lock:7' < <({ lock_file app:0.1.0 | sed '/^version = "/a "source" = "x"'; })
  local base=$BASE
  { lock_file app:0.1.0 serde:1.0.0:reg | sed 's/^version = 4$/other = 4/'; } >"$R/Cargo.lock"
  BASE=$(commit odd)
  lock_case "an unknown form before the change is reported once, not once for each package" 'dependencies Cargo.lock:0' < <(lock_file app:0.1.0 serde:1.0.0:reg)
  BASE=$base
  git -C "$R" checkout -q "$BASE"; rm "$R/Cargo.lock"; HEAD=$(commit gone)
  redline_run "lock: a deleted lockfile"
  rc_is 1
  rules_hit 'dependencies Cargo.lock:0'
  end_case
}
t_redline_release() {
  mkredline rust-desktop; base_repo
  printf 'release stored-format ^src/store/\n' >>"$G/redline-rust-desktop.txt"
  put src/store/a.rs 'fn a() {}\n'
  HEAD=$(commit head)
  redline_run "a release rule lists the path and does not stop the merge"
  rc_is 0
  findings_are
  has_line 'release: [stored-format] src/store/a.rs'
  grep -Fq '[stored-format] src/store/a.rs' "$tmp/summary" || why 'summary'
  end_case
  put src/store/b.rs 'use std::net::TcpStream;\n'
  HEAD=$(commit net)
  redline_run "a hard red line in such a file still stops it"
  rc_is 1
  rules_hit 'network src/store/b.rs:1'
  end_case
}
t_redline_file_to_directory() {
  mkredline rust-desktop; newrepo
  put src/net 'plain\n'
  BASE=$(commit base)
  rm "$R/src/net"
  put src/net/tcp.rs 'use std::net::TcpStream;\n'
  HEAD=$(commit head)
  redline_run "a file replaced by a directory: an added line is reported once, in the file that holds it"
  rc_is 1
  rules_hit 'network src/net/tcp.rs:1'
  end_case
}
t_redline_strict() {
  mkredline rust-desktop 'strict src/hooks/'; base_repo
  put src/hooks/k.rs 'fn k() {}\n'
  HEAD=$(commit head)
  redline_run "a Strict path is always a hard red line"
  rc_is 1
  rules_hit 'strict src/hooks/k.rs:0'
  end_case
}
t_redline_secret() {
  mkredline rust-desktop; base_repo
  local key; key="gh""p_$(printf 'a%.0s' {1..36})"
  put src/k.rs "const K: &str = \"$key\";\n"
  HEAD=$(commit head)
  redline_run "a credential is reported by place only and never printed"
  rc_is 1
  rules_hit 'secret src/k.rs:1'
  if printf '%s' "$OUT$(cat "$tmp/summary")" | grep -Fq "$key"; then why 'credential printed'; fi
  end_case
}
redline_change() { mkredline rust-desktop; base_repo; put Cargo.toml '[package]\n'; HEAD=$(commit head); }
# approved_by <login>: the run passed on that approval and still lists the red line.
approved_by() {
  rc_is 0
  has_line 'finding: [dependencies] Cargo.toml:0: changed a protected path'
  has_line "redline-guard: approved by $1 for head $HEAD"
  lacks_match '^::error'
  grep -Fxq "Approved by $1 for $HEAD." "$tmp/summary" || why 'summary lacks the approval'
}
# blocked [<latest review> <its commit>]: the run failed, lists the red line and tells how to approve.
blocked() {
  rc_is 1
  has_line 'finding: [dependencies] Cargo.toml:0: changed a protected path'
  has_line '::error file=Cargo.toml,title=cleanroom dependencies::changed a protected path'
  has_line "redline-guard: BLOCKED until an approver approves head $HEAD; after the approval, rerun this run: gh run rerun 424242 --failed"
  [ "$#" -eq 0 ] || has_line "redline-guard: the latest review by the-owner is $1 for commit $2, not an approval of head $HEAD"
  lacks_match 'approved by'
}
t_redline_approved() {
  redline_change
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "an approver's approval of this head passes and still lists the red line" synchronize
  approved_by the-owner
  [ "$(api_requests)" = 1 ] || why "$(api_requests) requests for one page of reviews"
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"The-Owner\"; \"$HEAD\")]"
  redline_run "the approver's login matches in any letter case"
  approved_by the-owner
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\"), review(2; \"COMMENTED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "a comment after the approval leaves it standing"
  approved_by the-owner
  end_case
  api_reviews "[review(1; \"CHANGES_REQUESTED\"; \"the-owner\"; \"$BASE\"), review(2; \"APPROVED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "an approval after a request for changes counts"
  approved_by the-owner
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\"), review(2; \"COMMENTED\"; \"the-owner\"; null), review(3; \"APPROVED\"; \"agent\"; \"$HEAD\")]"
  redline_run "a review without a commit or by another account does not disturb the approval"
  approved_by the-owner
  end_case
}
t_redline_not_approved() {
  redline_change
  api_reviews '[]'
  redline_run "no review at all blocks"
  blocked
  grep -Fq "approves $HEAD once" "$tmp/summary" || why 'summary does not say how to approve'
  grep -Fq 'gh run rerun 424242 --failed' "$tmp/summary" || why 'summary does not say how to rerun'
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$BASE\")]"
  redline_run "an approval of an older commit does not cover this head" synchronize
  blocked APPROVED "$BASE"
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"agent\"; \"$HEAD\")]"
  redline_run "an approval by the agent account, which is not an approver, does not approve"
  blocked
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\"), review(2; \"CHANGES_REQUESTED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "changes requested after the approval take it back"
  blocked CHANGES_REQUESTED "$HEAD"
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\"), review(2; \"DISMISSED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "a dismissed approval does not approve"
  blocked DISMISSED "$HEAD"
  end_case
  api_reviews "[review(1; \"COMMENTED\"; \"the-owner\"; \"$HEAD\"), review(2; \"PENDING\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "a comment or a pending review by the approver does not approve"
  blocked
  end_case
  api_reviews "[review(2; \"DISMISSED\"; \"the-owner\"; \"$HEAD\"), review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "reviews are taken in the order of their ids, not of the list"
  blocked DISMISSED "$HEAD"
  end_case
  api_reviews '[]'
  redline_run "the old redline-approved label added by an approver does not approve" labeled redline-approved the-owner
  blocked
  end_case
}
t_redline_pages() {
  redline_change
  api_reviews "[range(1; 151) | review(.; \"COMMENTED\"; \"someone\"; \"$HEAD\")] + [review(151; \"APPROVED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "an approval on the second page of reviews is found"
  approved_by the-owner
  [ "$(api_requests)" = 2 ] || why "$(api_requests) requests for two pages of reviews"
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\")] + [range(2; 102) | review(.; \"COMMENTED\"; \"someone\"; \"$HEAD\")] + [review(102; \"DISMISSED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "a dismissal on the second page takes back an approval on the first"
  blocked DISMISSED "$HEAD"
  [ "$(api_requests)" = 2 ] || why "$(api_requests) requests for two pages of reviews"
  end_case
  api_reviews "[range(1; 101) | review(.; \"COMMENTED\"; \"someone\"; \"$HEAD\")]"
  redline_run "a full first page is followed by a read of the empty second page"
  blocked
  [ "$(api_requests)" = 2 ] || why "$(api_requests) requests, want 2"
  end_case
}
t_redline_api_errors() {
  redline_change
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\")]"
  api_mode error
  redline_run "an HTTP error from the reviews API fails closed"
  rc_is 2
  has_line 'redline-guard: cannot read page 1 of the reviews: HTTP status 500'
  lacks_match 'approved by'
  end_case
  api_mode garbage
  redline_run "an answer that is not a list of reviews fails closed"
  rc_is 2
  has_line 'redline-guard: page 1 of the reviews is not a list of reviews'
  end_case
  api_mode down
  redline_run "an unreachable API fails closed"
  rc_is 2
  has_line 'redline-guard: cannot read page 1 of the reviews: curl exited with status 7'
  end_case
  api_mode ok
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\"), {id: 2, state: 7}]"
  redline_run "a review with a state that is not a string fails closed"
  rc_is 2
  has_line 'redline-guard: page 1 of the reviews is not a list of reviews'
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\"), review(2; \"SOMETHING_NEW\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "an unknown review state fails closed"
  rc_is 2
  has_line 'redline-guard: unknown review state SOMETHING_NEW'
  end_case
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\")]"
  TOKEN= redline_run "without GITHUB_TOKEN the reviews cannot be read, so nothing is approved"
  rc_is 2
  has_line 'redline-guard: GITHUB_TOKEN is required to read the reviews'
  [ "$(api_requests)" = 0 ] || why 'a request went out without a token'
  end_case
  redline_run "an event for another head is an error" synchronize '' agent "$BASE"
  rc_is 2
  has_line "redline-guard: the event is not for head $HEAD"
  end_case
  printf '{"action":"synchronize","pull_request":{"head":{"sha":"%s"}}}\n' "$HEAD" >"$tmp/event.json"
  begin "redline-guard: an event without a pull request number is an error"
  GITHUB_EVENT_PATH="$tmp/event.json" GITHUB_STEP_SUMMARY="$tmp/summary" REDLINE_PROJECT=$RULES \
    GITHUB_TOKEN=test-token GITHUB_REPOSITORY=example/repo GITHUB_API_URL=http://api.invalid \
    FAKE_API="$tmp/api" PATH="$tmp/bin:$PATH" run "$G/redline-guard.sh" "$BASE" "$HEAD"
  rc_is 2
  has_line 'redline-guard: the event has no pull request number'
  end_case
}
t_redline_no_approver() {
  redline_change
  cp "$here/packs/redline/redline-common.txt" "$G/"
  api_reviews "[review(1; \"APPROVED\"; \"the-owner\"; \"$HEAD\")]"
  redline_run "the shipped rules name no approver, so nobody can approve"
  blocked
  has_line 'redline-guard: redline-common.txt names no approver, so no review can approve'
  end_case
}
t_redline_bad_rules() {
  redline_change
  printf 'path broken (\n' >>"$G/redline-rust-desktop.txt"
  redline_run "an invalid regular expression fails closed"
  rc_is 2
  has_line "redline-guard: invalid regular expression in 'path broken ('"
  end_case
  RULES=missing
  redline_run "an unknown rule set fails closed"
  rc_is 2
  has_line 'redline-guard: redline-missing.txt not found next to the script'
  end_case
}
t_redline_workflow() {
  [ "$own_gates" = 1 ] || return
  begin "redline-guard: the workflow runs from the base, reads the reviews and cannot be skipped"
  local wf="$here/packs/redline/redline-guard.yml"
  grep -Eq '^  pull_request_target:' "$wf" || why 'event'
  grep -Eq '^    types: \[opened, synchronize, reopened\]( +#.*)?$' "$wf" || why 'event types'
  if sed 's/#.*//' "$wf" | grep -Eq 'labeled|pull_request_review'; then why 'a label or review event'; fi
  grep -Eq '^  pull-requests: read( +#.*)?$' "$wf" || why 'pull-requests: read'
  if grep -Eq ':[[:space:]]*write' "$wf"; then why 'a write scope'; fi
  grep -Eq '^          GITHUB_TOKEN: \$\{\{ github\.token \}\}( +#.*)?$' "$wf" || why 'GITHUB_TOKEN for the guard step'
  if grep -Eq '^[[:space:]]*(-[[:space:]]*)?if:' "$wf"; then why 'a condition could skip the required job'; fi
  if grep -Eq 'github\.event\.(label|sender|pull_request\.(title|body|labels|head\.ref))' "$wf"; then why 'untrusted interpolation'; fi
  [ "$(grep -o 'actions/checkout@[0-9a-f]*' "$wf")" = "$(grep -o 'actions/checkout@[0-9a-f]*' "$here/packs/rust/cleanroom-diff.yml")" ] || why 'checkout pin'
  OUT=''
  end_case
}

# ---------------------------------------------------------------- run

printf 'gate tests: scripts from %s\n' "$gates_src"
for t in $(declare -F | awk '$3 ~ /^t_/ { print $3 }'); do
  case "$t" in *"${GATE_TESTS-}"*) ;; *) continue ;; esac # GATE_TESTS=<part of a case name> runs a subset
  case " ${ws_cases[*]} " in
    *" $t "*) if [ "$have_cargo" != 1 ]; then skip "dependency job: $t" "needs cargo and jq"; continue; fi ;;
  esac
  case "$t" in t_redline_*) if [ ! -f "$redline_src/redline-guard.sh" ]; then skip "redline-guard: $t" "not installed"; continue; fi ;; esac
  "$t"
done
printf '\n%s passed, %s failed, %s skipped\n' "$passed" "$failed" "$skipped"
[ "$failed" -eq 0 ]
