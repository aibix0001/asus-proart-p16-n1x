#!/bin/bash
# Abort whatever is in progress in a port worktree and return to its branch.
set -euo pipefail
T=$1/wt-$2
git -C "$T" cherry-pick --abort 2>/dev/null || true
git -C "$T" reset -q --hard
git -C "$T" checkout -q "p16-$2"
git -C "$T" log --oneline -1
