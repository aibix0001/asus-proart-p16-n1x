#!/usr/bin/env python3
"""Resolve git conflict blocks in one file by a stated rule.

Usage: resolve.py <file> <rule>[,<rule>...]   one rule per conflict block, in file order
  ours | theirs | ours+theirs | theirs+ours
"""
import re
import sys

path, rules = sys.argv[1], sys.argv[2].split(",")
s = open(path).read()
pat = re.compile(r"<<<<<<< [^\n]*\n(.*?)(?:\|\|\|\|\|\|\| [^\n]*\n.*?)?=======\n(.*?)>>>>>>> [^\n]*\n", re.S)
blocks = pat.findall(s)
assert len(blocks) == len(rules), (len(blocks), len(rules))
it = iter(rules)


def sub(m):
    ours, theirs = m.group(1), m.group(2)
    return {"ours": ours, "theirs": theirs, "ours+theirs": ours + theirs, "theirs+ours": theirs + ours}[next(it)]


open(path, "w").write(pat.sub(sub, s))
