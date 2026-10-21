local luatab_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "luatab.nvim")
local nvim_web_devicons_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-web-devicons")

return {
  dir = luatab_dir,
  requires = { dir = nvim_web_devicons_dir },
  config = function()
    require("luatab").setup({})
  end,
}
