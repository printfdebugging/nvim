STYLUA ?= $(HOME)/.local/share/nvim/mason/bin/stylua

.PHONY: reformat

reformat:
	$(STYLUA) init.lua lua after
