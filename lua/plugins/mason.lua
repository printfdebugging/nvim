local mason_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason.nvim")

return {
	dir = mason_dir,
	cmd = { "Mason", "MasonInstall", "MasonUninstall", "MasonUninstallAll", "MasonUpdate", "MasonLog" },
	config = function()
		require("mason").setup({ auto_install = true })
	end,
}
