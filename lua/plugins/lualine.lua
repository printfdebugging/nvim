local lualine_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "lualine.nvim")
local nvim_webdevicons_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-web-devicons")

return {
   dir = lualine_dir,
   dependencies = {
      { dir = nvim_webdevicons_dir },
   },
   config = function()
      local theme = require("lualine.themes.tomorrow_night")
      theme.normal.c.bg = "#191a1b"
      theme.inactive.a.bg = "#191a1b"
      theme.inactive.b.bg = "#191a1b"
      theme.inactive.c.bg = "#191a1b"

      require("lualine").setup({

         options = {
            theme = theme,
            section_separators = { left = "", right = "" },
            component_separators = { left = "", right = "" },
         },
         -- https://github.com/bibjaw99/workstation/blob/master/config_dotfiles/config/nvim/lua/grimmvim/plugins/ui/lualine.lua
         -- thanks bibjaw99 :)
         sections = {
            lualine_a = {},
            lualine_b = {
               {
                  "tabs",
                  use_mode_colors = false,
                  tabs_color = {

                     active = { fg = "#b8bcc0", bg = "#2c3036" },
                     inactive = { fg = "#6e757d", bg = "#191a1b" },
                  },
                  mode = 2,
                  path = 0,
                  max_length = function()
                     return vim.o.columns - 1
                  end,

                  symbols = {
                     modified = " ●",
                     alternate_file = "",
                     directory = "",
                  },

                  fmt = function(name, context)
                     local devicons = require("nvim-web-devicons")
                     local icon, _ = devicons.get_icon(name, nil, { default = true })
                     return icon .. " " .. name
                  end,
               },
            },
            lualine_c = {},
            lualine_x = {},
            lualine_y = {
               -- "branch",
               -- "searchcount",
               -- "selectioncount",
               -- "lsp_status",
               -- "encoding",
               -- "filetype",
            },
            lualine_z = {
               -- "location",
            },
         },
      })
   end,
}
