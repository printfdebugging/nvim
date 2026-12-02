local comment_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "Comment.nvim")

return {
	dir = comment_dir,
	event = "VeryLazy",
	config = function()
		require("Comment").setup({
			opleader = {
				line = "gc",
				block = "gb",
			},
		})
	end,
}
