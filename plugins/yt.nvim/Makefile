NVIM ?= nvim
SPECS := $(wildcard tests/*_spec.lua)

.PHONY: test format

# Each spec runs in a Neovim of its own, without any user configuration.
test:
	@status=0; \
	for spec in $(SPECS); do \
		$(NVIM) --headless --clean -l tests/run.lua $$spec || status=1; \
	done; \
	exit $$status

format:
	stylua lua plugin tests
