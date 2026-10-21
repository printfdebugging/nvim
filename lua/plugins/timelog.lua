local timelog_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "timelog")
local volt_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "volt")

return {
   dir = timelog_dir,
   dependencies = {
      { dir = volt_dir },
   },
   event = "VeryLazy",
   cmd = "Stats",
   config = function()
      require("timelog").setup()
   end,
}
