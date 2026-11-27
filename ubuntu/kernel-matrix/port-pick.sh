#!/bin/bash
# Cherry-pick one patch of the p16-7.3 series, by subject prefix, onto a port worktree
#. On a conflict it stops; resolve, then run port-continue.sh.
# Usage: port-pick.sh <matrix dir> <version> <subject prefix>
set -uo pipefail
export GIT_AUTHOR_NAME=build GIT_AUTHOR_EMAIL=build@localhost GIT_COMMITTER_NAME=build GIT_COMMITTER_EMAIL=build@localhost
T=$1/wt-$2
c=$(git -C "$1/port" log --format='%H %s' v7.3..p16-7.3 | awk -v p="$3" 'index($2,p)==1{print $1}')
[ -n "$c" ] || { echo "no commit $3"; exit 1; }
if git -C "$T" cherry-pick "$c" >/dev/null 2>&1; then echo "LOCAL picked $3" | tee -a "$1/logs/port-$2.txt"; else git -C "$T" status --short | grep -v '^[AM] '; fi
