local neogit_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "neogit")
local plenary_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "plenary.nvim")
local diffview_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "diffview.nvim")
local telescope_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "telescope.nvim")

return {
   dir = neogit_dir,
   priority = 1000,
   dependencies = {
      { dir = plenary_dir },
      { dir = diffview_dir },
      { dir = telescope_dir },
   },
   config = function()
      require("neogit").setup({
         status = {
            recent_commit_count = 50,
         },
         highlight = {
            italic = false,
            bold = false,
            underline = false,
         },
         commit_view = {
            kind = "vsplit",
         },

         signs = {
            hunk = { "", "" },
            item = { "", "" },
            section = { "", "" },
         },
      })
   end,
}
