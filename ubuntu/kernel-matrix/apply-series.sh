#!/bin/bash
# Apply a patch series to an unpacked kernel tree and classify every patch.
# Usage: apply-series.sh <tree> <patch dir> <series file> <report file>
#   ok        applies with --fuzz=0
#   fuzz      applies with fuzz 3
#   upstream  already in the tree (reverse-applies cleanly), skipped
#   FAIL      does not apply; tree left untouched for this patch
# Every applied patch is one git commit, so a failed one can be ported by hand afterwards.
set -u
TREE=$1; PDIR=$2; SERIES=$3; REPORT=$4
G="git -C $TREE -c user.name=build -c user.email=build@localhost"
: > "$REPORT"
try() { # <patch args...>: apply for real, roll the tree back if it fails
	if patch -d "$TREE" -p1 -s --no-backup-if-mismatch "$@" < "$f" >/dev/null 2>&1; then return 0; fi
	$G reset -q --hard; $G clean -qfd; return 1
}
while read -r p; do
	[ -n "$p" ] || continue
	f=$PDIR/$p
	# Real applies, not --dry-run: a file with several mails changes the same source
	# file more than once, and a dry run does not carry the earlier changes forward.
	if try -N --fuzz=0; then r=ok
	elif try -R -f --fuzz=0; then r=upstream; $G reset -q --hard; $G clean -qfd
	elif try -N --fuzz=3; then r=fuzz
	else r=FAIL
	fi
	echo "$r $p" >> "$REPORT"
	case $r in ok|fuzz) $G add -A >/dev/null; $G commit -q -m "$p" >/dev/null ;; esac
done < "$SERIES"
cut -d' ' -f1 "$REPORT" | sort | uniq -c
