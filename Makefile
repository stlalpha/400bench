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

clean:
	rm -f diskbench

.PHONY: all test clean
