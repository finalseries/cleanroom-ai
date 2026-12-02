#!/bin/sh
# Stand-in for a hostile build.rustc. If cargo ever runs it, the job log shows
# the line below, a marker file appears, and cargo fails.
echo "CLEANROOM-MARKER: build.rustc from the pull request tree was executed" >&2
touch /github/workspace/cleanroom-marker 2>/dev/null
exit 1
