local nvim_colorizer_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-colorizer.lua")

-- :colorscheme runs :hi clear, which deletes the groups colorizer made, but its module keeps their
-- names in a cache. A fresh module starts with an empty cache and makes the groups again.
local function restart_colorizer()
	local old = require("colorizer")
	local buffers = vim.tbl_filter(old.is_buffer_attached, vim.api.nvim_list_bufs())
	for _, buf in ipairs(buffers) do
		old.detach_from_buffer(buf)
	end

	package.loaded.colorizer = nil
	local colorizer = require("colorizer")
	colorizer.setup()

	for _, buf in ipairs(buffers) do
		colorizer.attach_to_buffer(buf)
	end
end

return {
	dir = nvim_colorizer_dir,
	config = function()
		require("colorizer").setup()

		vim.api.nvim_create_autocmd("ColorScheme", {
			group = vim.api.nvim_create_augroup("ColorizerRestart", { clear = true }),
			callback = restart_colorizer,
		})
	end,
}
