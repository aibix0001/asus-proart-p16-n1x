#!/bin/bash
# After resolving a STOP conflict by hand in <matrix dir>/wt-<version>: stage it, finish the
# cherry-pick, note it in the report and carry on with port-rebase.sh.
# Usage: port-continue.sh <matrix dir> <target version> [note]
set -euo pipefail
M=$1; V=$2; NOTE=${3:-resolved by hand}
export GIT_AUTHOR_NAME=build GIT_AUTHOR_EMAIL=build@localhost
export GIT_COMMITTER_NAME=build GIT_COMMITTER_EMAIL=build@localhost
T=$M/wt-$V
if grep -rIl -E '^(<<<<<<<|>>>>>>>) ' $(git -C "$T" diff --name-only --diff-filter=U | sed "s|^|$T/|") 2>/dev/null | grep .; then
	echo "conflict markers left"; exit 1
fi
git -C "$T" add -A
git -C "$T" -c core.editor=true cherry-pick --continue >/dev/null
echo "PORTED $(git -C "$T" log -1 --format=%s) [$NOTE]" >> "$M/logs/port-$V.txt"
exec "$(dirname "$0")/port-rebase.sh" "$M" "$V"
