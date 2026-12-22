#!/bin/sh
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

for mode in end each; do
    ./diskbench "$tmp/scratch" 1 4 32 "$mode" > "$tmp/results"
    test ! -e "$tmp/scratch"
    awk -F, '
      NR == 1 { if ($1 != "phase" || NF != 8) exit 1; next }
      { if (NF != 8 || $3 != 4096 || $4 <= 0 || $5 <= 0 || $6 <= 0) exit 1 }
      NR == 2 { if ($1 != "sequential_write" || $2 != 256) exit 1 }
      NR == 3 { if ($1 != "sequential_read" || $2 != 256 || $8 != "none") exit 1 }
      NR == 4 { if ($1 != "random_write" || $2 != 32) exit 1 }
      NR == 5 { if ($1 != "random_read" || $2 != 32 || $8 != "none") exit 1 }
      END { if (NR != 5) exit 1 }
    ' "$tmp/results"
done

printf 'preserve me\n' > "$tmp/existing"
if ./diskbench "$tmp/existing" 1 4 1 2>/dev/null; then exit 1; fi
test "$(cat "$tmp/existing")" = 'preserve me'
ln -s "$tmp/existing" "$tmp/link"
if ./diskbench "$tmp/link" 1 4 1 2>/dev/null; then exit 1; fi
test "$(cat "$tmp/existing")" = 'preserve me'
test -L "$tmp/link"
for invalid in 0 -1 1025 1x 999999999999999999999999999; do
    if ./diskbench "$tmp/scratch" "$invalid" 4 1 2>/dev/null; then exit 1; fi
    test ! -e "$tmp/scratch"
done
if ./diskbench "$tmp/scratch" 1 3 1 2>/dev/null; then exit 1; fi
if ./diskbench "$tmp/scratch" 1 4 0 2>/dev/null; then exit 1; fi
if ./diskbench "$tmp/scratch" 1 4 1 invalid 2>/dev/null; then exit 1; fi
test ! -e "$tmp/scratch"
echo 'Smoke tests passed'
