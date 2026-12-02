ODIN ?= odin

.PHONY: test check gen gen-check

test:
	$(ODIN) test retro -define:ODIN_TEST_THREADS=1 -vet-unused-imports

check:
	$(ODIN) check retro -vet -strict-style -no-entry-point

gen:
	python3 tools/gen.py

# Fails if the committed generated files differ from what tools/gen.py produces.
gen-check: gen
	git diff --exit-code -- retro
