#!/bin/sh
# Check the saved native report and its matching persistent history.
set -eu
report=${1:?Usage: check-native-counter-report.sh report.txt history.txt units}
history=${2:?Missing history}
units=${3:?Missing expected device count}
run=$(awk '/^Run: / { print $2; exit }' "$report")
[ -n "$run" ] || { echo 'Missing run ID'; exit 1; }
awk -v units="$units" '
 /PER-DISK COUNTERS: IDLE WINDOW/ { idle++ }
 /PER-DISK COUNTERS: WORKLOAD WINDOW/ { active++ }
 /^Unit .*controller\/actuator/ { devices++ }
 /^  Requests R [0-9]+ W [0-9]+; blocks R [0-9]+ W [0-9]+/ { counts++ }
 /Disk counters unavailable/ { bad=1 }
 /^END OF REPORT - disk snapshots processed/ { complete++ }
 END { if (bad || idle!=1 || active!=1 || devices!=2*units ||
           counts!=2*units || complete!=1) exit 1 }
' "$report"
awk -F, -v run="$run" -v units="$units" '
 $1=="diskcount" && $2==run && $4 ~ /^  Requests R / { rows[$3]++ }
 END { if (rows["idle"]!=units || rows["workload"]!=units) exit 1 }
' "$history"
echo "Native disk-counter report checks passed: $run, $units device entries"
