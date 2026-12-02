#!/usr/bin/env bash
# Tests for the cleanroom-ai gate scripts.
#
# Usage: tests/gates.sh [<gate-dir>]
#
# Builds throwaway git repositories in a temporary directory and runs the gate
# scripts from <gate-dir> (default: .github/cleanroom of this repository)
# against them. Point <gate-dir> at an older copy of the scripts to see which
# cases that copy fails. Where a script does not exist in that copy, the case
# runs what the older workflow ran instead (noted in the case).
#
# Cases marked [linux] need real symlinks on disk and are skipped elsewhere.
# Cases that run cargo need cargo and jq and are skipped when either is missing.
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
unset CLEANROOM_CARGO_ROOT

# Strings the gates react to.
TAG="SPDX-License""-Identifier:"
CR="Copy""right"
GAP="GAP"
gap_id() { printf '%s-%s' "${GAP}" "$1"; }
PHRASE="Permi""ssion is hereby granted, free of charge, to any person obtaining a copy"

linux=0
[ "$(uname -s)" = Linux ] && linux=1
have_cargo=0
command -v cargo >/dev/null && command -v jq >/dev/null && have_cargo=1

passed=0 failed=0 skipped=0
OUT='' RC=0

# ---------------------------------------------------------------- helpers

ngates=0
# mkgates [extra policy lines...]: a copy of the gate scripts with a test policy.
mkgates() {
  local d="$tmp/gates$((ngates += 1))" l
  mkdir -p "$d"
  cp "$gates_src"/*.sh "$d"/
  {
    printf 'spdx MIT\nspdx Apache-2.0\nspdx LLVM-exception\n'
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

# Lines a GitHub runner could read as workflow commands: only the gates' own
# fixed-format annotations may appear.
injected() { printf '%s\n' "$OUT" | sed 's/^[[:space:]]*//' | grep '^::' | grep -Ev '^::error (file=|title=)' || true; }

# expect <name> <exit status> [<pattern the output must match>]
expect() {
  local name=$1 want=$2 pat=${3-} why=''
  [ "$RC" = "$want" ] || why="exit status $RC, want $want"
  if [ -z "$why" ] && [ -n "$pat" ] && ! printf '%s\n' "$OUT" | grep -Eq -- "$pat"; then why="output does not match /$pat/"; fi
  if [ -z "$why" ] && [ -n "$(injected)" ]; then why="output has an injected workflow command"; fi
  if [ -z "$why" ]; then
    passed=$((passed + 1)); printf 'ok      %s\n' "$name"
  else
    failed=$((failed + 1)); printf 'FAILED  %s: %s\n' "$name" "$why"
    printf '%s\n' "$OUT" | sed 's/^/        | /' | head -n 25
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

diff_case() { # <name> <exit status> <pattern>; head is HEAD of $R
  run "$G/diff-scan.sh" "$BASE" "$HEAD"
  expect "diff-scan: $1" "$2" "${3-}"
}

t_diff_clean() {
  mkgates; base_repo
  put src/a.rs 'pub fn a() -> u8 {\n    2\n}\n'
  put src/b.rs "// $TAG MIT OR Apache-2.0\n/* $TAG (MIT OR Apache-2.0) */\n// $TAG Apache-2.0 WITH LLVM-exception\n// $CR 2026 The test authors\n"
  HEAD=$(commit head)
  diff_case "clean change with allowed SPDX expressions passes" 0 'passed'
}
t_diff_foreign() {
  mkgates; base_repo
  put src/b.rs "// $TAG GPL-3.0-only\n// $CR 2020 Example Upstream\n// $PHRASE\n"
  HEAD=$(commit head)
  diff_case "foreign SPDX id, copyright holder and license text fail" 1 '\[spdx\].*GPL-3.0-only'
}
t_diff_spdx_comma() {
  mkgates; base_repo
  put src/b.rs "// $TAG MIT, GPL-3.0-only\n"
  HEAD=$(commit head)
  diff_case "[H3] SPDX expression with a comma fails as unparsable" 1 '\[spdx\]'
}
t_diff_spdx_slash() {
  mkgates; base_repo
  put src/b.rs "// $TAG MIT/GPL-2.0-only\n"
  HEAD=$(commit head)
  diff_case "[H3] SPDX expression with a slash fails as unparsable" 1 '\[spdx\]'
}
t_diff_spdx_dangling() {
  mkgates; base_repo
  put src/b.rs "// $TAG MIT AND\n"
  HEAD=$(commit head)
  diff_case "[H3] incomplete SPDX expression fails" 1 '\[spdx\].*cannot be parsed'
}
t_diff_spdx_lowercase_tag() {
  mkgates; base_repo
  put src/b.rs "# $(printf '%s' "$TAG" | tr 'A-Z' 'a-z') GPL-3.0-only\n"
  HEAD=$(commit head)
  diff_case "[H3] SPDX tag in lower case is still read" 1 '\[spdx\].*GPL-3.0-only'
}
t_diff_utf16() {
  mkgates; base_repo
  printf '// %s GPL-3.0-only\n' "$TAG" | iconv -f UTF-8 -t UTF-16LE >"$R/src/c.rs"
  HEAD=$(commit head)
  diff_case "[H3] UTF-16 file the rules cannot read fails" 1 '\[encoding\]'
}
t_diff_tree_read_error() {
  mkgates; base_repo
  put keep/one.txt 'kept\n'
  BASE=$(commit base2)
  put src/a.rs 'pub fn a() -> u8 {\n    3\n}\n'
  HEAD=$(commit head)
  drop_object "$(git -C "$R" rev-parse "$HEAD:keep")"
  diff_case "[H3] unreadable tree object is a read error, not a pass" 2
}
t_diff_manifest_read_error() {
  mkgates; base_repo
  put Cargo.toml '[workspace]\nmembers = ["crates/x"]\n'
  put crates/x/Cargo.toml '[package]\nname = "x"\nversion = "0.1.0"\n'
  BASE=$(commit base2)
  put src/a.rs 'pub fn a() -> u8 {\n    3\n}\n'
  HEAD=$(commit head)
  drop_object "$(git -C "$R" rev-parse "$HEAD:crates/x/Cargo.toml")"
  diff_case "[H3] unreadable Cargo.toml is a read error, not 'no workspace table'" 2
}
t_diff_bad_patch() {
  mkgates; base_repo
  put src/a.rs 'pub fn a() -> u8 {\n    4\n}\n'
  HEAD=$(commit head)
  # A git that appends a line no patch contains to every --unified=0 diff.
  mkdir -p "$tmp/shim"
  cat >"$tmp/shim/git" <<'EOF'
#!/usr/bin/env bash
"$REAL_GIT" "$@"
rc=$?
case " $* " in *" diff "*" --unified=0 "*) printf 'not part of any patch\n' ;; esac
exit $rc
EOF
  chmod +x "$tmp/shim/git"
  OUT=$(cd "$R" && PATH="$tmp/shim:$PATH" "$G/diff-scan.sh" "$BASE" "$HEAD" 2>&1); RC=$?
  expect "diff-scan: [H3] a patch it cannot parse fails" 1 '\[patch\]'
}
t_diff_odd_name() {
  mkgates; base_repo
  index_add 100644 "$(blob 'data\n')" $'vendor/x\n::warning::injected by a file name'
  index_add 100644 "$(blob "// $TAG GPL-3.0-only\n")" $'src/tab\tname "q".rs'
  HEAD=$(commit_index head)
  diff_case "[H3/M3] odd file names are reported escaped, never as workflow commands" 1 '\[vendored-path\] vendor/x\\x0A::warning'
}
t_diff_nested_workspace() {
  mkgates; base_repo
  put Cargo.toml '[workspace]\nmembers = ["crates/*"]\n'
  put crates/y/Cargo.toml '[package]\nname = "y"\nversion = "0.1.0"\n\n[workspace]\n'
  HEAD=$(commit head)
  diff_case "nested workspace table fails" 1 '\[cargo-layout\].*workspace table'
}
t_diff_exempt() {
  mkgates 'exempt third_party/'; base_repo
  put third_party/lib.c "// $TAG GPL-3.0-only\n"
  HEAD=$(commit head)
  diff_case "exempt path in policy.txt is skipped" 0 'passed'
}

# ---------------------------------------------------------------- gap-gate

template=$(cat "$here/templates/specs/GAPS.md")
gap_case() { # <name> <exit status> <pattern>
  run "$G/gap-gate.sh" "$HEAD"
  expect "gap-gate: $1" "$2" "${3-}"
}
gaps_repo() { # <entries text>
  base_repo
  put specs/req.md 'REQ-7 The answer.\n'
  printf '%s\n%b' "$template" "$1" >"$R/specs/GAPS.md"
  HEAD=$(commit head)
}

t_gap_template() {
  mkgates; gaps_repo ''
  gap_case "the template's own text is valid" 0 '0 open and 0 resolved'
}
t_gap_open() {
  mkgates; gaps_repo "\n## $(gap_id 01)\nStatus: open\nQuestion: What happens on overflow?\n"
  gap_case "open entry fails" 1 'is open'
}
t_gap_resolved() {
  mkgates; gaps_repo "\n## $(gap_id 01)\nStatus: resolved\nQuestion: What happens on overflow?\nSpec: REQ-7\n"
  gap_case "resolved entry naming a requirement in specs/ passes" 0 '0 open and 1 resolved'
}
t_gap_resolved_missing() {
  mkgates; gaps_repo "\n## $(gap_id 01)\nStatus: resolved\nQuestion: What happens on overflow?\nSpec: REQ-8\n"
  gap_case "resolved entry naming a missing requirement fails" 1 'does not occur in specs/'
}
t_gap_h3() {
  mkgates; gaps_repo "\n### $(gap_id 02)\nStatus: open\nQuestion: Which byte order?\n"
  gap_case "[H4] entry under a level-3 heading fails" 1 'GAPS.md line'
}
t_gap_case() {
  mkgates; gaps_repo "\n## Gap-02\nStatus: open\nQuestion: Which byte order?\n"
  gap_case "[H4] entry heading in another letter case fails" 1 'GAPS.md line'
}
t_gap_preamble() {
  mkgates; base_repo
  put specs/GAPS.md "# Spec gaps\n\n$(gap_id 03) Status: open. Question: Which byte order?\n"
  HEAD=$(commit head)
  gap_case "[H4] gap id outside any entry fails" 1 'before the first entry heading'
}
t_gap_trailing() {
  mkgates; gaps_repo "\n## $(gap_id 04)\nStatus: resolved\nQuestion: Which byte order?\nSpec: REQ-7\nStatus: open\n"
  gap_case "[H4] unexpected line inside an entry fails" 1 'unexpected line'
}
t_gap_symlink() {
  mkgates; base_repo
  put specs/other.md "## $(gap_id 05)\nStatus: open\nQuestion: Which byte order?\n"
  commit other >/dev/null
  index_add 120000 "$(blob 'other.md')" specs/GAPS.md
  HEAD=$(commit_index head)
  gap_case "[H4] GAPS.md that is a symlink fails" 1 'not a regular file'
}
t_gap_read_error() {
  mkgates; gaps_repo "\n## $(gap_id 06)\nStatus: open\nQuestion: Which byte order?\n"
  drop_object "$(git -C "$R" rev-parse "$HEAD:specs/GAPS.md")"
  gap_case "[H4] unreadable GAPS.md is a read error, not 'file absent'" 2
}
t_gap_utf16() {
  mkgates; base_repo
  mkdir -p "$R/specs"
  printf '## %s\nStatus: open\nQuestion: Which byte order?\n' "$(gap_id 07)" | iconv -f UTF-8 -t UTF-16LE >"$R/specs/GAPS.md"
  HEAD=$(commit head)
  gap_case "[H4] UTF-16 GAPS.md fails" 1 'not UTF-8'
}
t_gap_marker() {
  mkgates; base_repo
  put src/a.rs "pub fn a() -> u8 {\n    todo!(\"$(gap_id 08)\")\n}\n"
  git -C "$R" add -A
  index_add 100644 "$(blob "// $(gap_id 09)\n")" $'src/x\n::warning::injected.rs'
  HEAD=$(commit_index head)
  gap_case "markers outside specs/ fail and odd names are escaped" 1 'marker outside specs/: src/a.rs:2:'
}

# ---------------------------------------------------------------- prepare-tree

prep_case() { # <name> <exit status> <pattern>
  run "$G/prepare-tree.sh" "$HEAD" pr
  expect "prepare-tree: $1" "$2" "${3-}"
}
t_prep_config() {
  mkgates; base_repo
  put .cargo/config.toml '[build]\nrustc = "x"\n'
  put rust-toolchain.toml '[toolchain]\nchannel = "1.0.0"\n'
  put crates/x/deny.toml '[licenses]\n'
  HEAD=$(commit head)
  prep_case "tool configuration is removed" 0 'removed: pr/\.cargo'
  if [ "$RC" = 0 ] && { [ -e "$R/pr/.cargo" ] || [ -e "$R/pr/rust-toolchain.toml" ] || [ -e "$R/pr/crates/x/deny.toml" ]; }; then
    failed=$((failed + 1)); printf 'FAILED  prepare-tree: tool configuration is still on disk\n'
  fi
}
t_prep_symlink_cargo() {
  mkgates; base_repo
  put cfg/config.toml '[build]\nrustc = "x"\n'
  commit cfg >/dev/null
  index_add 120000 "$(blob 'cfg')" .cargo
  HEAD=$(commit_index head)
  prep_case "[M1] a symlinked .cargo is rejected from the raw tree" 1 'rejected: symlink.*\.cargo'
  [ ! -e "$R/pr" ] || { failed=$((failed + 1)); printf 'FAILED  prepare-tree: the tree was written before the symlink was rejected\n'; }
}
t_prep_gitlink() {
  mkgates; base_repo
  index_add 160000 "$BASE" vendored-sub
  HEAD=$(commit_index head)
  prep_case "[M1] a gitlink (submodule) is rejected" 1 'rejected: gitlink'
}
t_prep_symlink_allowed() {
  [ "$linux" = 1 ] || { skip "prepare-tree: [linux] allowed symlinks inside and outside the tree" "needs real symlinks"; return; }
  mkgates 'allow-symlink docs/readme' 'allow-symlink docs/out'
  base_repo
  mkdir -p "$R/docs"; ln -s ../README.md "$R/docs/readme"
  HEAD=$(commit head)
  prep_case "[linux] an allowed symlink inside the tree is kept" 0 'ready at'
  base_repo
  mkdir -p "$R/docs"; ln -s ../../../../../../../etc "$R/docs/out"
  HEAD=$(commit head)
  prep_case "[linux] an allowed symlink that leaves the tree is rejected" 1 'resolves outside the tree'
}
t_prep_symlink_cargo_linux() {
  [ "$linux" = 1 ] || { skip "prepare-tree: [linux] symlinked .cargo on disk" "needs real symlinks"; return; }
  mkgates; base_repo
  put cfg/config.toml '[build]\nrustc = "x"\n'
  ln -s cfg "$R/.cargo"
  mkdir -p "$R/crates/y"; ln -s ../../cfg "$R/crates/y/.cargo"
  HEAD=$(commit head)
  prep_case "[linux][M1] symlinked .cargo directories committed from disk are rejected" 1 'rejected: symlink.*crates/y/\.cargo'
}

# ---------------------------------------------------------------- workspace check

# Runs what the dependency job runs before cargo-deny. Where the gate copy has
# no workspace-check.sh (the old gate), the old job ran diff-scan's layout
# rules and prepare-tree only.
deps_case() { # <name> <exit status> <pattern>
  local all=''
  run "$G/diff-scan.sh" "$BASE" "$HEAD"; all=$OUT
  if [ "$RC" = 0 ]; then run "$G/prepare-tree.sh" "$HEAD" pr; all="$all"$'\n'"$OUT"; fi
  if [ "$RC" = 0 ] && [ -x "$G/workspace-check.sh" ]; then run "$G/workspace-check.sh" pr; all="$all"$'\n'"$OUT"; fi
  OUT=$all
  expect "dependency job: $1" "$2" "${3-}"
}
ws_repo() { # <members line> <extra crate dir or ''>
  base_repo
  put Cargo.toml "[workspace]\n$1\nresolver = \"2\"\n"
  put crates/a/Cargo.toml '[package]\nname = "a"\nversion = "0.1.0"\nedition = "2021"\n'
  put crates/a/src/lib.rs '//! a\n'
  BASE=$(commit base2)
  if [ -n "$2" ]; then
    put "$2/Cargo.toml" "[package]\nname = \"b\"\nversion = \"0.1.0\"\nedition = \"2021\"\n\n[dependencies]\nanything = \"*\"\n"
    put "$2/src/lib.rs" '//! b\n'
  else
    put crates/a/src/lib.rs '//! a, changed\n'
  fi
  HEAD=$(commit head)
}
t_ws_ok() {
  [ "$have_cargo" = 1 ] || { skip "dependency job: workspace cases" "needs cargo and jq"; return; }
  mkgates; ws_repo 'members = ["crates/*"]' crates/b
  deps_case "every Cargo.toml is a workspace member" 0 'passed'
}
t_ws_nonmember() {
  [ "$have_cargo" = 1 ] || return
  mkgates; ws_repo 'members = ["crates/*"]' tools/b
  deps_case "[H5] a Cargo.toml outside the workspace members fails" 1 '\[workspace-member\] "tools/b/Cargo.toml"'
}
t_ws_excluded() {
  [ "$have_cargo" = 1 ] || return
  mkgates; ws_repo $'members = ["crates/*"]\nexclude = ["crates/b"]' crates/b
  deps_case "[H5] an excluded crate fails" 1 '\[workspace-member\] "crates/b/Cargo.toml"'
}

# ---------------------------------------------------------------- fetch-pr

# Where the gate copy has no fetch-pr.sh (the old gate), run what the old
# workflow ran: git fetch --no-tags origin "+refs/pull/${PR}/head:refs/remotes/pr/head"
fetch_case() { # <name> <exit status> <pattern> ; args in FETCH_ARGS
  if [ -x "$G/fetch-pr.sh" ]; then
    run "$G/fetch-pr.sh" "${FETCH_ARGS[@]}"
  else
    run git fetch -q --no-tags origin "+refs/pull/${FETCH_ARGS[0]}/head:refs/remotes/pr/head"
  fi
  expect "fetch-pr: $1" "$2" "${3-}"
}
fetch_repos() {
  base_repo
  ORIGIN=$R
  git -C "$ORIGIN" switch -q -c topic
  put src/a.rs 'pub fn a() -> u8 {\n    5\n}\n'
  EVENT_HEAD=$(commit head1)
  git -C "$ORIGIN" update-ref refs/pull/1/head "$EVENT_HEAD"
  git -C "$ORIGIN" switch -q main
  R="$tmp/clone$nrepo"
  git clone -q "$ORIGIN" "$R"
  git -C "$R" checkout -q --detach "$BASE"
}
t_fetch_match() {
  mkgates; fetch_repos
  FETCH_ARGS=(1 "$BASE" "$EVENT_HEAD")
  fetch_case "[H2] head matching the event passes" 0
}
t_fetch_moved() {
  mkgates; fetch_repos
  git -C "$ORIGIN" switch -q topic
  local saved=$R; R=$ORIGIN
  put src/a.rs 'pub fn a() -> u8 {\n    6\n}\n'
  git -C "$ORIGIN" update-ref refs/pull/1/head "$(commit head2)"
  R=$saved
  FETCH_ARGS=(1 "$BASE" "$EVENT_HEAD")
  fetch_case "[H2] head that moved after the event fails" 1 'not the event.s head commit'
}
t_fetch_wrong_base() {
  mkgates; fetch_repos
  git -C "$R" fetch -q origin "+refs/pull/1/head:refs/remotes/pr/head"
  git -C "$R" checkout -q --detach refs/remotes/pr/head
  FETCH_ARGS=(1 "$BASE" "$EVENT_HEAD")
  fetch_case "[H2] checkout that is not the event's base commit fails" 1 'not the event.s base commit'
}

# ---------------------------------------------------------------- copies

t_copies() {
  [ "$own_gates" = 1 ] || return
  local f ok=1
  for f in diff-scan.sh gap-gate.sh fetch-pr.sh policy.txt; do
    cmp -s "$here/gates/$f" "$here/.github/cleanroom/$f" || { ok=0; printf 'FAILED  copies: gates/%s differs from .github/cleanroom/%s\n' "$f" "$f"; }
  done
  for f in lock-delta.sh prepare-tree.sh workspace-check.sh; do
    cmp -s "$here/packs/rust/$f" "$here/.github/cleanroom/$f" || { ok=0; printf 'FAILED  copies: packs/rust/%s differs from .github/cleanroom/%s\n' "$f" "$f"; }
  done
  local n
  n=$(diff "$here/packs/rust/cleanroom-gate.yml" "$here/.github/workflows/cleanroom-gate.yml" | grep -c '^>')
  [ "$n" = 2 ] || { ok=0; printf 'FAILED  copies: the installed workflow differs from the pack in %s lines, want 2\n' "$n"; }
  if [ "$ok" = 1 ]; then passed=$((passed + 1)); printf 'ok      copies: installed gate files match their sources\n'; else failed=$((failed + 1)); fi
}

# ---------------------------------------------------------------- run

printf 'gate tests: scripts from %s\n' "$gates_src"
for t in $(declare -F | awk '$3 ~ /^t_/ { print $3 }'); do
  case "$t" in *"${GATE_TESTS-}"*) ;; *) continue ;; esac # GATE_TESTS=<part of a case name> runs a subset
  "$t"
done
printf '\n%s passed, %s failed, %s skipped\n' "$passed" "$failed" "$skipped"
[ "$failed" -eq 0 ]
