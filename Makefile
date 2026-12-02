ODIN ?= odin

.PHONY: test check

test:
	$(ODIN) test retro -define:ODIN_TEST_THREADS=1 -vet-unused-imports

check:
	$(ODIN) check retro -vet -strict-style -no-entry-point
