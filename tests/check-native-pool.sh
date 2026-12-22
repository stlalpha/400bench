#!/bin/sh
# Validate a real V3R2 private-pool report and its exported history together.
set -eu
report=${1:?Usage: check-native-pool.sh report.txt results.csv pool-kib records}
csv=${2:?Missing history}
pool=${3:?Missing expected pool KiB}
records=${4:?Missing expected record count}
run=$(awk '/^Run: / {print $2; exit}' "$report")
[ -n "$run" ] || { echo 'No native run ID'; exit 1; }
for text in 'EXECUTION: VERIFIED PRIVATE POOL' 'Dataset/pool ratio:' \
  'IDLE' 'WORKLOAD' 'DB faults/s:' 'Non-DB faults/s:' \
  'END OF REPORT - disk snapshots processed.'; do
  grep -F "$text" "$report" >/dev/null || { echo "Missing $text"; exit 1; }
done
awk -F, -v run="$run" -v pool="$pool" -v records="$records" '
 $1==run {
   phase=$2; sub(/[[:space:]]+$/, "", phase); phases[phase]++
   if(phase=="VERIFIED" && $3+0!=records) bad=1
 }
 $1=="pool" && $2==run {
   pools++
   paging=$9; gsub(/[[:space:]]/, "", paging)
   if(NF!=10 || $3+0!=pool || $4+0!=pool || $5+0<=2 || $6+0!=1 ||
      $7+0!=50 || $8+0!=2000 || paging!="*FIXED" || $10+0!=records*4) bad=1
 }
 $1=="poolstats" && $2==run {
   interval=$3; gsub(/[[:space:]]/, "", interval); stats[interval]++
   if(NF!=8 || length($4)!=6 || $4 !~ /^[0-9]+$/ || $4+0<=0) bad=1
   for(i=5;i<=8;i++) {gsub(/[[:space:]]/, "", $i); if($i !~ /^[0-9]+$/) bad=1}
 }
 END {
   if(bad || pools!=1 || stats["IDLE"]!=1 || stats["WORKLOAD"]!=1 ||
      phases["RNGBASE"]!=1 || phases["SEQWRITE"]!=1 || phases["SEQREAD"]!=1 ||
      phases["RANDREAD"]!=1 || phases["RANDUPDT"]!=1 || phases["VERIFIED"]!=1) exit 1
 }
' "$csv"
echo "Native private-pool checks passed: $run, $pool KiB, $records records"
