local nvim_autopairs_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-autopairs")

return {
  dir = nvim_autopairs_dir,
  event = "InsertEnter",
  opts = {}, -- this is equalent to setup({}) function
}
