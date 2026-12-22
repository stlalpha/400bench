#!/bin/sh
# Validate exported output from the actual V3R2 benchmark, not a local simulator.
set -eu
mode=${1:?Usage: check-native-cache.sh MODE report.txt results.csv}
report=${2:?Missing native report}
csv=${3:?Missing native CSV history}
run=$(awk '/^Run: / {print $2; exit}' "$report")
[ -n "$run" ] || { echo 'No native run ID'; exit 1; }
awk -v mode="$mode" '
 /^Run: / && index($0,"Read cache: " mode) {cache++}
 /^PASS:/ {pass++}
 /^END OF REPORT - disk snapshots processed/ {complete++}
 END {if(cache!=1 || pass!=1 || complete!=1) exit 1}
' "$report"
awk -F, -v run="$run" -v mode="$mode" '
 $1==run {
   sub(/[[:space:]]+$/, "", $9)
   if(NF!=9 || $9!=mode) bad=1
   sub(/[[:space:]]+$/, "", $2)
   seen[$2]++; total++
 }
 END {
   if(bad || total!=6 || seen["RNGBASE"]!=1 || seen["SEQWRITE"]!=1 ||
      seen["SEQREAD"]!=1 || seen["RANDREAD"]!=1 || seen["RANDUPDT"]!=1 ||
      seen["VERIFIED"]!=1) exit 1
 }
' "$csv"
echo "Native cache-mode checks passed: $run $mode"
