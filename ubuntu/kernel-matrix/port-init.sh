#!/bin/bash
# Build the porting repository for the mainline kernels:
# plain Linux 7.3 as tag v7.3, the Omarchy aarch64 + PR 1958 series on top as one
# commit per patch file (branch p16-7.3), and each target base as an unrelated root
# commit (tags base-<version>). port-rebase.sh then carries the series over.
# Usage: port-init.sh <matrix dir> <patch dir> <series file> <target version>...
set -euo pipefail
M=$1; PDIR=$2; SERIES=$3; shift 3
HERE=$(cd "$(dirname "$0")" && pwd)
export GIT_AUTHOR_NAME=build GIT_AUTHOR_EMAIL=build@localhost
export GIT_COMMITTER_NAME=build GIT_COMMITTER_EMAIL=build@localhost
R=$M/port
if [ ! -d "$R/.git" ]; then
	rm -rf "$R"; mkdir -p "$R"
	tar -xf "$M/src/linux-7.3.tar.xz" -C "$R" --strip-components=1
	git -C "$R" init -q -b p16-7.3
	git -C "$R" add -A >/dev/null
	git -C "$R" commit -q -m "linux 7.3"
	git -C "$R" tag v7.3
	"$HERE/apply-series.sh" "$R" "$PDIR" "$SERIES" "$M/logs/apply-7.3.txt"
fi
for v in "$@"; do
	git -C "$R" rev-parse -q --verify "refs/tags/base-$v" >/dev/null && continue
	T=$M/tmp-$v; rm -rf "$T"; mkdir -p "$T"
	tar -xf "$M"/src/linux-"$v".tar.* -C "$T" --strip-components=1
	git -C "$T" init -q -b "base-$v"
	git -C "$T" add -A >/dev/null
	git -C "$T" commit -q -m "linux $v"
	git -C "$R" fetch -q "$T" "base-$v"
	git -C "$R" tag "base-$v" FETCH_HEAD
	rm -rf "$T"
done
git -C "$R" tag -l
