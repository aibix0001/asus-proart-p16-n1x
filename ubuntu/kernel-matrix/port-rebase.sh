#!/bin/bash
# Carry the p16-7.3 series over to another base with three-way merges.
# Usage: port-rebase.sh <matrix dir> <target version>
# Works in <matrix dir>/wt-<version> on branch p16-<version>. Re-run to continue.
#   ok        picked cleanly
#   upstream  became empty: the change is already in the new base
#   SKIP      conflict in a patch that is not N1x/P16 specific (0xxx, 2xxx, 8xxx): left out
#   (SKIP_RE=<regex> leaves matching patches out without trying them)
#   STOP      conflict in an N1x/P16 patch (1xxx, 9xxx): resolve in the worktree, run
#             "git cherry-pick --continue" there, then re-run this script
set -uo pipefail
M=$1; V=$2
export GIT_AUTHOR_NAME=build GIT_AUTHOR_EMAIL=build@localhost
export GIT_COMMITTER_NAME=build GIT_COMMITTER_EMAIL=build@localhost
R=$M/port; T=$M/wt-$V; REPORT=$M/logs/port-$V.txt; DONE=$M/logs/port-$V.done
[ -d "$T" ] || { git -C "$R" worktree add -q "$T" -b "p16-$V" "base-$V"; : > "$REPORT"; : > "$DONE"; }
G="git -C $T"
if [ -f "$($G rev-parse --git-dir)/CHERRY_PICK_HEAD" ]; then echo "cherry-pick in progress in $T"; exit 2; fi
for c in $(git -C "$R" rev-list --reverse v7.3..p16-7.3); do
	grep -q "^$c" "$DONE" && continue
	name=$(git -C "$R" log -1 --format=%s "$c")
	if [ -n "${SKIP_RE:-}" ] && [[ $name =~ $SKIP_RE ]]; then r=SKIP; name="$name [left out on purpose]"
	elif $G cherry-pick "$c" >/dev/null 2>&1; then r=ok
	elif [ -z "$($G status --porcelain)" ]; then $G cherry-pick --skip >/dev/null 2>&1; r=upstream
	else
		files=$($G diff --name-only --diff-filter=U | tr '\n' ' ')
		case $name in
		1*|9*)	echo "STOP $name [$files]" | tee -a "$REPORT"; echo "$c" >> "$DONE"; exit 1 ;;
		*)	$G cherry-pick --abort; r="SKIP"; name="$name [$files]" ;;
		esac
	fi
	echo "$r $name" >> "$REPORT"; echo "$c" >> "$DONE"
done
cut -d' ' -f1 "$REPORT" | sort | uniq -c
