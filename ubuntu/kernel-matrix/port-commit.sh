#!/bin/bash
# Commit local changes in a port worktree. Usage: port-commit.sh <matrix dir> <version> <subject>
set -euo pipefail
export GIT_AUTHOR_NAME=build GIT_AUTHOR_EMAIL=build@localhost GIT_COMMITTER_NAME=build GIT_COMMITTER_EMAIL=build@localhost
git -C "$1/wt-$2" add -A
git -C "$1/wt-$2" commit -q -m "$3"
echo "LOCAL $3" >> "$1/logs/port-$2.txt"
git -C "$1/wt-$2" log --oneline -1
