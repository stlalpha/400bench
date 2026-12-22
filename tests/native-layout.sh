#!/bin/sh
# V3R2 fixed-format RPG and DDS statements end at column 80.
set -eu
awk '
  /\t/ { print FILENAME ":" FNR ": tab in fixed-format source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds QSOURCE source width"; bad=1
  }
  FILENAME ~ /\.(RPGLE|DSPF)$/ && length($0) > 80 && substr($0,7,1) != "*" {
    print FILENAME ":" FNR ": RPG/DDS source exceeds column 80"; bad=1
  }
  FILENAME ~ /\.RPGLE$/ && substr($0,6,1) == "C" &&
    substr($0,26,10) ~ /^CALLB? +$/ && substr($0,36,1) == "\047" &&
    index(substr($0,37,13), "\047") == 0 {
    print FILENAME ":" FNR ": CALL literal exceeds fixed factor-2 field"; bad=1
  }
  END { exit bad }
' native/*.RPGLE native/*.PF native/*.CLP native/*.CMD native/*.DSPF native/*.PRTF tests/native-pool/*.CLP tests/native-pool/*.PF tests/native-pool/*.RPGLE
echo 'Native source layout checks passed'
