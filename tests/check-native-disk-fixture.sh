#!/bin/sh
# Check output from the real native PRTREPORT using the adjacent fixture inputs.
set -eu
report=${1:?Usage: check-native-disk-fixture.sh exported-report.txt}
awk '
 /report continued/ {pages++}
 /Fixture pagination line 080/ {preamble++}
 /END OF REPORT - disk snapshots processed/ {complete++}
 /Row 00001 ~Requests: 000000000000123/ {first++}
 /Row 00003 ~Requests: 000000000000000/ {zero++}
 /Row 00004 ~Requests: 000000000000001/ {repeat_header++}
 /Request estimate unavailable: unrecognized rate format/ {bad_rate++}
 /Request estimate unavailable: elapsed time invalid or zero/ {bad_time++}
 /Busy \[##########          \]/ {half_busy++}
 /Busy \[####################\]/ {full_busy++}
 /Row 00002 ~Requests:/ {wrong++}
 END {
   if(first!=1 || zero!=1 || repeat_header!=1 || bad_rate!=1 ||
      bad_time!=1 || half_busy!=1 || full_busy!=1 || wrong ||
      pages<2 || preamble!=1 || complete!=1) {
     print "Native disk fixture assertions FAILED"; exit 1
   }
   print "Native disk fixture assertions passed"
 }' "$report"
