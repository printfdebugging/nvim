-- yt.nvim: search YouTube, download and play videos, from a view in Neovim.

local M = {}

function M.setup(options)
	require("yt.config").setup(options)
end

function M.open()
	require("yt.ui").open()
end

function M.close()
	require("yt.ui").close()
end

function M.toggle()
	require("yt.ui").toggle()
end

return M
