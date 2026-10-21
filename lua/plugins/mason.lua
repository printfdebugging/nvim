local mason_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason.nvim")

return {
  dir = mason_dir,
  config = function()
    require("mason").setup({ auto_install = true })
  end,
}
