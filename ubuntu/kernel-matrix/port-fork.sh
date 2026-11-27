#!/bin/bash
# Start a variant of an existing port: new worktree wt-<new> on branch
# p16-<new>, starting at p16-<old>, with tag base-<new> = base-<old>. port-filter.sh and
# build-mainline.sh then work on <new>. Usage: port-fork.sh <matrix dir> <old version> <new version>
set -euo pipefail
M=$1; OLD=$2; NEW=$3
git -C "$M/port" tag -f "base-$NEW" "base-$OLD" >/dev/null
git -C "$M/port" worktree add -q "$M/wt-$NEW" -b "p16-$NEW" "p16-$OLD"
cp "$M/logs/port-$OLD.txt" "$M/logs/port-$NEW.txt"
echo "FORKED from p16-$OLD" >> "$M/logs/port-$NEW.txt"
git -C "$M/wt-$NEW" log --oneline -1
