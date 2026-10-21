local nvim_treesitter_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-treesitter")

return {
  dir = nvim_treesitter_dir,
  build = ":TSUpdate",
  config = function()
    local configs = require("nvim-treesitter.configs")
    configs.setup({
      auto_install = true, -- don't automatically install the parsers
      ensure_installed = {
        "c",
        "cpp",
        "markdown",
        "markdown_inline",
        "doxygen",
        "svelte",
        "diff",
        "lua",
        "vim",
        "vimdoc",
        "go",
        "gitcommit",
        "python",
        "java",
        "bash",
        "html",
        "yaml",
        "ini",
        "toml",
      },
      sync_install = false,
      highlight = {
        enable = true,
        additional_vim_regex_highlighting = false,
      },
      indent = { enable = false },
    })
  end,
}
