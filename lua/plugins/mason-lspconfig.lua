local mason_lspconfig_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason-lspconfig.nvim")
local mason_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason.nvim")
local nvim_lspconfig_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-lspconfig")

return {
	dir = mason_lspconfig_dir,
	event = "VeryLazy",
	dependencies = {
		{ dir = mason_dir },
		{ dir = nvim_lspconfig_dir },
	},
	config = function()
		local servers = {
			"lua_ls",
			"jsonls",
			"rust_analyzer",
			"clangd",
			"svelte",
			"mesonlsp",
			"glsl_analyzer",
			"neocmake",
			"pyright",
			"ts_ls",
			"html",
			"ansiblels",
			"bashls",
			"cssls",
			"emmet_ls",
		}

		-- Mason builds gopls with go.
		if vim.fn.executable("go") == 1 then
			table.insert(servers, "gopls")
		end

		require("mason-lspconfig").setup({
			automatic_enable = false,
			ensure_installed = servers,
		})
	end,
}
