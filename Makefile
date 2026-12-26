.PHONY: test test-busybox test-lua

test:
	./tests/run.sh

test-busybox:
	./tests/run-busybox.sh

test-lua:
	./tests/test-lua-syntax.sh
