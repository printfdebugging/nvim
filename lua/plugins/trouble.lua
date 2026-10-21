local trouble_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "trouble.nvim")

return {
  dir = trouble_dir,
  opts = {}, -- for default options, refer to the configuration section for custom setup.
  cmd = "Trouble",
  keys = {
    {
      "<leader>ox",
      "<cmd>Trouble diagnostics toggle<cr>",
      desc = "Diagnostics (Trouble)",
    },
  },
}
