#!/bin/sh
set -eu
report=${1:?Usage: check-native-cpu-report.sh report.txt history.txt}
history=${2:?Missing history}
run=$(awk '/^Run: / {print $2; exit}' "$report")
[ -n "$run" ] || { echo 'Missing run ID'; exit 1; }
awk '
 /^CPU\/RNG baseline:/ { rng++ }
 /^Dhrystone 2.1:/ { cpu++; rate=$3+0; dmips=$5+0 }
 /^Iterations:/ { n=$2+0; secs=$5+0; if ($6=="validation" && $7=="PASS") valid++ }
 /^Runs after disk snapshots;/ { separate++ }
 /^END OF REPORT - disk snapshots processed/ { complete++ }
 function abs(x) {return x<0?-x:x}
 END {
   if(rng!=1 || cpu!=1 || valid!=1 || separate!=1 || complete!=1 ||
      n!=25000 || secs<10 || rate<=0 || dmips<=0) exit 1
   if(abs(rate-n/secs)>0.051 || abs(dmips-rate/1757)>0.0006) exit 1
 }
' "$report"
awk -F, -v run="$run" '
 $1=="dhrystone" && $2==run && $3 ~ /^Dhrystone 2.1:/ { score++ }
 $1=="dhrystone" && $2==run && $3 ~ /^Iterations:/ { details++ }
 END {if(score!=1 || details!=1) exit 1}
' "$history"
echo "Native Dhrystone report checks passed: $run"
