#!/bin/bash
# Abort the cherry-pick in progress and drop the last <n> commits of a port worktree
#. Usage: port-drop.sh <matrix dir> <version> <n> <note>
set -euo pipefail
T=$1/wt-$2
git -C "$T" cherry-pick --abort 2>/dev/null || true
[ "$3" -gt 0 ] && git -C "$T" reset -q --hard "HEAD~$3"
echo "DROPPED last $3 commit(s) [$4]" >> "$1/logs/port-$2.txt"
git -C "$T" log --oneline -1
