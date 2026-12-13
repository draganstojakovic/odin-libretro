ODIN ?= odin

.PHONY: test check gen gen-check package-check

test:
	$(ODIN) test retro -define:ODIN_TEST_THREADS=1 -vet -strict-style

check:
	$(ODIN) check retro -vet -strict-style -no-entry-point
	$(ODIN) check examples/minimal -collection:odin-libretro=$(CURDIR) -vet -strict-style

gen:
	python3 tools/gen.py

# Fails if the committed generated files differ from what tools/gen.py produces.
gen-check: gen
	git diff --exit-code -- retro

# Builds the release archives and proves a downstream project can compile against them.
package-check:
	tools/test_package.sh
