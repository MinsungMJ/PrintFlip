#!/bin/sh
# Checks printer data made from testraster: complete job, and the ink setup
# that was confirmed on a real G1910 (600 dpi, plain paper, color).
# The printer silently drops jobs with an ink setup it does not know.
hex=$(od -An -v -tx1 "$1" | tr -d ' \n')
has() { case $hex in *"$1"*) ;; *) echo "missing: $2" >&2; exit 1 ;; esac; }
text() { printf %s "$1" | od -An -v -tx1 | tr -d ' \n'; }
has "$(text StartJob)" "job start"
has "$(text EndJob)" "job end"
has 1b2864040002580258 "600 dpi setting"
has 1b287418008080010100020200030200030100020000 "ink setup"
has 1b284c0400434d594b "C, M, Y, K data"
has 1b2846 "image data"
has 1b286502 "skipping of blank areas (is gutenprint-g1910.patch applied?)"
has 1b28770100001b2843 "Canon's command order (is gutenprint-g1910.patch up to date?)"
