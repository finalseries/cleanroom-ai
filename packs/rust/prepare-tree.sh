#!/usr/bin/env bash
# cleanroom-ai Rust pack: materialise the pull request tree for cargo.
#
# Usage: prepare-tree.sh <head-ref> <dir>
#
# Creates a detached worktree of <head-ref> at <dir>, then deletes from it
# every .cargo entry, every rust-toolchain and rust-toolchain.toml, and every
# deny.toml, whatever their type (directory, file or symlink). cargo then runs
# with the base branch's configuration only. A pull request that changes those
# files is not rejected here; code-owner review holds it.
set -euo pipefail
export LC_ALL=C

die() { printf 'prepare-tree: %s\n' "$*" >&2; exit 2; }

[ "$#" -eq 2 ] || die "usage: prepare-tree.sh <head-ref> <dir>"
head_ref=$1
dir=$2

cd "$(git rev-parse --show-toplevel)"
git rev-parse --verify --quiet "${head_ref}^{commit}" >/dev/null || die "cannot resolve head ref"
[ ! -e "$dir" ] || die "$dir already exists"

git -c advice.detachedHead=false worktree add --detach "$dir" "$head_ref" >/dev/null

neutralise() {
  find "$dir" -path "$dir/.git" -prune -o \
    \( -name .cargo -o -name rust-toolchain -o -name rust-toolchain.toml -o -name deny.toml \) "$@"
}

removed=$(neutralise -prune -print)
if [ -n "$removed" ]; then
  printf 'prepare-tree: removing tool configuration from the pull request tree:\n'
  printf '%s\n' "$removed" | sed 's/^/  removed: /'
  neutralise -prune -exec rm -rf -- {} +
else
  printf 'prepare-tree: no .cargo, rust-toolchain or deny.toml entries in the pull request tree\n'
fi

left=$(neutralise -prune -print)
[ -z "$left" ] || die "could not remove: $left"
printf 'prepare-tree: %s is ready at %s\n' "$(git -C "$dir" rev-parse HEAD)" "$dir"
