local nvim_colorizer_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-colorizer.lua")

return {
  dir = nvim_colorizer_dir,
  config = function()
    require("colorizer").setup()
  end,
}
