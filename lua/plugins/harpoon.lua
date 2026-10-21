local harpoon_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "harpoon")
local plenary_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "plenary.nvim")

return {
  dir = harpoon_dir,
  dependencies = {
    { dir = plenary_dir },
  },
  config = false,
}
