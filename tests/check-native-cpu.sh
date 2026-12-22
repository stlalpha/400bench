#!/bin/sh
set -eu
cpu_test_dir=$(mktemp -d)
trap 'rm -rf "$cpu_test_dir"' EXIT HUP INT TERM
# Keep the original two compilation units separate and prohibit inlining.
${CC:-cc} -std=gnu89 -O2 -fno-inline -Wno-implicit-int -Wno-return-type \
  -Wno-deprecated-non-prototype -Wno-implicit-function-declaration -Dmain=dhrystone_entry -Dclock=test_clock \
  -c cpu/dhrystone/port/dhry_1.c -o "$cpu_test_dir/one.o"
${CC:-cc} -std=gnu89 -O2 -fno-inline -Wno-implicit-int -Wno-return-type \
  -Wno-deprecated-non-prototype -Wno-implicit-function-declaration \
  -c cpu/dhrystone/port/dhry_2.c -o "$cpu_test_dir/two.o"
${CC:-cc} tests/native-cpu/integration.c "$cpu_test_dir/one.o" \
  "$cpu_test_dir/two.o" -o "$cpu_test_dir/test"
"$cpu_test_dir/test" > "$cpu_test_dir/output" 2>&1
[ "$(cat "$cpu_test_dir/output")" = 'Dhrystone integration tests passed' ]
cat "$cpu_test_dir/output"
"$cpu_test_dir/test" direct > "$cpu_test_dir/direct"
grep -Fx 'Validation PASS' "$cpu_test_dir/direct" >/dev/null
grep -Fx 'Dhrystone 2.1 DMIPS: 0.711' "$cpu_test_dir/direct" >/dev/null
# Compare the actual timed workload and all benchmark procedures to upstream.
python3 - <<'PY'
from pathlib import Path
original = Path('cpu/dhrystone/upstream/dhry_1.c').read_text()
port = Path('cpu/dhrystone/port/dhry_1.c').read_text()
def loop(s):
    return s[s.index('  for (Run_Index = 1;'):s.index('  } /* loop "for Run_Index" */')]
assert loop(original) == loop(port), 'Dhrystone timed workload changed'
assert original[original.index('\nProc_1 ('):].strip() == port[port.index('\nProc_1 ('):].strip()
a = Path('cpu/dhrystone/upstream/dhry_2.c').read_text()
b = Path('cpu/dhrystone/port/dhry_2.c').read_text()
assert a == b, 'Dhrystone second compilation unit changed'
print('Dhrystone workload and procedures match upstream')
PY
