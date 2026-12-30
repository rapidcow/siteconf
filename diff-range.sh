#!/bin/sh
# $Id: diff-range.sh 2026-12-21 17:13:32 -0600 codex $
ORIG=2e1b9a0f2496db95fdbfa6b3924f0d9d3689254b
HEAD=d616e1f72659121e8b30d7373be999c802ab2efb

~/tree/utils/diff-range $ORIG 10 $HEAD
