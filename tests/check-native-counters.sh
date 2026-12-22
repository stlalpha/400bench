#!/bin/sh
set -eu
counter_test_dir=$(mktemp -d)
trap 'rm -rf "$counter_test_dir"' EXIT HUP INT TERM
${CC:-cc} -std=c89 -Wall -Wextra -Werror -I tests/native-counters \
  tests/native-counters/counters.c -o "$counter_test_dir/counters"
"$counter_test_dir/counters"
