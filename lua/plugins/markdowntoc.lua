local markdowntoc = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "markdown-toc.nvim")

return {
  dir = markdowntoc,
  ft = "markdown", -- Lazy load on markdown filetype
  cmd = { "Mtoc" }, -- Or, lazy load on "Mtoc" command
  opts = {
    -- Your configuration here (optional)
  },
}
