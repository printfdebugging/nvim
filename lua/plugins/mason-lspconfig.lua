local mason_lspconfig_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason-lspconfig.nvim")
local mason_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason.nvim")
local nvim_lspconfig_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-lspconfig")

return {
   dir = mason_lspconfig_dir,
   dependencies = {
      { dir = mason_dir },
      { dir = nvim_lspconfig_dir },
   },
   config = function()
      require("mason").setup()
      require("mason-lspconfig").setup({
         automatic_enable = false,
         ensure_installed = {
            "lua_ls",
            "jsonls",
            "rust_analyzer",
            "clangd",
            "svelte",
            "mesonlsp",
            "glsl_analyzer",
            "neocmake",
            "pyright",
            "gopls",
            "ts_ls",
            "html",
            "ansiblels",
            "bashls",
            "cssls",
            "emmet_ls",
         },
      })
   end,
}
