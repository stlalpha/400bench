#!/bin/sh
set -eu
dir=${1:?Usage: check-native-cpu-ui.sh capture-directory}
grep -F 'Dhrystone: 25,000 iterations' "$dir/setup.txt" >/dev/null
grep -F 'RNG overhead' "$dir/progress-cpu.txt" >/dev/null
grep -F 'Dhrystone CPU' "$dir/progress-cpu.txt" >/dev/null
grep -F 'Running 25,000 iterations' "$dir/progress-cpu.txt" >/dev/null
grep -F 'Private pool' "$dir/progress-cpu.txt" >/dev/null
grep -F 'VERIFIED / PASS' "$dir/final.txt" >/dev/null
grep -F 'CPU/RNG baseline:' "$dir/final.txt" >/dev/null
grep -F 'Dhrystone 2.1:' "$dir/final.txt" >/dev/null
grep -F 'DMIPS' "$dir/final.txt" >/dev/null
echo 'Native Dhrystone setup, progress and result-card checks passed'
