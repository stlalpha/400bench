CC ?= cc
CFLAGS ?= -O2 -std=c89 -Wall -Wextra -Wpedantic

all: diskbench

diskbench: src/diskbench.c
	$(CC) $(CFLAGS) -o $@ $<

test: diskbench
	sh tests/smoke.sh
	sh tests/native-layout.sh
	sh tests/check-native-counters.sh
	sh tests/check-native-cpu.sh
	sh tests/suite-build.sh
	sh tests/suite-discover.sh
	sh tests/suite-primitives.sh
	sh tests/suite-stats.sh
	sh tests/suite-results.sh
	sh tests/suite-driver.sh
	sh tests/suite-collect.sh
	sh tests/suite-pool.sh

clean:
	rm -f diskbench

.PHONY: all test clean
