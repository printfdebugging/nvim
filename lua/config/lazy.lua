local lazypath = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "lazy.nvim")
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
	spec = { { import = "plugins" } },
	change_detection = { notify = false },
})
