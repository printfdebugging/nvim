local imgclip_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "img-clip.nvim")

return {
   dir = imgclip_dir,
   event = "VeryLazy",
   opts = {
      default = {
         relative_to_current_file = true,
         drag_and_drop = { insert_mode = true },
         template = "|$FILE_NAME|",
      },

      filetypes = {
         markdown = {
            url_encode_path = true,
            template = "![$FILE_NAME_NO_EXT]($FILE_PATH)",
            -- template = '<img src="$FILE_PATH" alt="$FILE_NAME_NO_EXT" style="display: block; max-width: 250px; max-height: 150px; width: auto; height: auto;">',
         },
      },
   },
   keys = {
      { "<leader>p", "<cmd>PasteImage<cr>", desc = "Paste image from system clipboard" },
   },
}
