#!/bin/sh
# Validate captured native 5250 screens from the end-to-end workflow.
set -eu
dir=${1:?Usage: check-native-guide.sh capture-directory}
require() { grep -F "$2" "$dir/$1.txt" >/dev/null || {
  echo "Missing '$2' in $1" >&2; exit 1;
}; }
require setup 'CONFIGURE YOUR RUN'
require setup 'Random operations'
require setup '*NORMAL'
require invalid-records 'Records must be 1 - 32767.'
require invalid-ops 'Random operations must be 1 - 1000000.'
require invalid-force 'Write policy: *NONE or *EACH.'
require invalid-cache 'Read cache: *NORMAL or *PURGE.'
require running 'Running...'
require running 'RNG overhead         Done '
require running 'Sequential write     Done '
require running 'Sequential read      Done '
require running 'Random read          Done '
require running 'Random update        Done '
require running 'Verify contents      Running...'
require running '*PURGE'
require final 'VERIFIED / PASS'
require final '*PURGE'
require final '0000064'
require final 'Dhrystone 2.1:'
require notes 'Short runs check operation.'
if grep -i 'smoke' "$dir/notes.txt" >/dev/null; then
  echo 'Developer-only wording remains in measurement notes' >&2; exit 1
fi
require direct 'VERIFIED / PASS'
require direct '*NORMAL'
require direct '0000001'
echo 'Native guided workflow screen checks passed'
