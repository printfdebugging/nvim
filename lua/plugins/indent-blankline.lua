local indent_blankline_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "indent-blankline.nvim")

return {
	dir = indent_blankline_dir,
	event = "VeryLazy",
	main = "ibl",
	config = function()
		-- A help file indents a code block from prose at the left edge, so a guide at the first
		-- level would stand alone at column zero with nothing beside it.
		local hooks = require("ibl.hooks")
		hooks.register(hooks.type.WHITESPACE, function(tick, bufnr, row, whitespace)
			if vim.bo[bufnr].filetype ~= "help" then
				return whitespace
			end
			return hooks.builtin.hide_first_space_indent_level(tick, bufnr, row, whitespace)
		end)

		-- The lines an image is drawn over in a help file get no guides, so none show beside it.
		hooks.register(hooks.type.SKIP_LINE, function(_, bufnr, row, line)
			return vim.bo[bufnr].filetype == "help" and require("config.core.helpbox").under_image(bufnr, row, line)
		end)

		require("ibl").setup({
			indent = { char = "│" },
			whitespace = {
				remove_blankline_trail = false,
			},
			scope = { enabled = false },
		})
		-- The plugin's own exclusion list, without help. setup only adds to that list.
		require("ibl").overwrite({
			exclude = {
				filetypes = {
					"norg",
					"lspinfo",
					"packer",
					"checkhealth",
					"man",
					"gitcommit",
					"TelescopePrompt",
					"TelescopeResults",
					"",
				},
			},
		})
	end,
}
