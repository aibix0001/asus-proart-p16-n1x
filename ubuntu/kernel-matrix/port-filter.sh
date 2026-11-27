#!/bin/bash
# Rebuild a port branch without the commits whose subject matches a regex
#. Usage: port-filter.sh <matrix dir> <version> <drop regex> [keep regex]
# A commit matching the keep regex stays even if it matches the drop regex.
# Stops on the first conflict (a kept commit that depended on a removed one).
set -euo pipefail
M=$1; V=$2; RE=$3; KEEP=${4:-^$}
export GIT_AUTHOR_NAME=build GIT_AUTHOR_EMAIL=build@localhost GIT_COMMITTER_NAME=build GIT_COMMITTER_EMAIL=build@localhost
T=$M/wt-$V; G="git -C $T"
OLD=$($G rev-parse HEAD)
$G checkout -q --detach "base-$V"
n=0; k=0
for c in $($G rev-list --reverse "base-$V..$OLD"); do
	s=$($G log -1 --format=%s "$c")
	if [[ $s =~ $RE ]] && ! [[ $s =~ $KEEP ]]; then n=$((n+1)); continue; fi
	$G cherry-pick "$c" >/dev/null 2>&1 || { echo "CONFLICT keeping: $s"; $G status --short | grep -v '^[AM] ' | head; exit 1; }
	k=$((k+1))
done
$G branch -f "p16-$V" HEAD
$G checkout -q "p16-$V"
echo "FILTERED removed $n commits matching $RE (except $KEEP), kept $k" | tee -a "$M/logs/port-$V.txt"
