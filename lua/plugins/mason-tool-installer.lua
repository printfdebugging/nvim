local mason_tool_installer_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason-tool-installer.nvim")
local mason_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason.nvim")
local nvim_lspconfig_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-lspconfig")

return {
  dir = mason_tool_installer_dir,
  dependencies = {
    { dir = mason_dir },
    { dir = nvim_lspconfig_dir },
  },
  config = function()
    require("mason").setup()
    require("mason-tool-installer").setup({
      ensure_installed = {
        -- formatters and linters
        "shellcheck",
        "shfmt",
        "stylua",
        "prettier",
        "black",
      },

      auto_update = true,
      run_on_start = true,
      start_delay = 3000,
      debounce_hours = 50,
    })
  end,
}
