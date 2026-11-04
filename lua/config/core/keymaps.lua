----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

local helpers = require("config.core.helpers")

vim.g.mapleader = " "

local normal_mode_leader_keymaps = {
   { "w", ":update!<CR>" },
   { "q", ":q!<CR>" },
   { "e", ":NvimTreeFindFileToggle!<CR>" },
   { "y", ':"+y' },
   { "Y", ':"+Y' },
   { "D", ":Lspsaga show_line_diagnostics<CR>" },
   { "st", ":Stats<CR>" },
   -- { "d", ":Lspsaga show_cursor_diagnostics<CR>" },
   { "1", ':lua require("harpoon.ui").nav_file(1)<CR>' },
   { "2", ':lua require("harpoon.ui").nav_file(2)<CR>' },
   { "3", ':lua require("harpoon.ui").nav_file(3)<CR>' },
   { "4", ':lua require("harpoon.ui").nav_file(4)<CR>' },
   { "5", ':lua require("harpoon.ui").nav_file(5)<CR>' },

   -- TODO: add more dap keybindings
   { "db", ":DapToggleBreakpoint<CR>" },
   { "dn", helpers.startGdbAtCurrentLine },
   { "dc", ":DapContinue<CR>" },
   { "dx", ":DapTerminate<CR>" },
   { "dk", ": lua require('dap.ui.widgets').hover()<CR>" },

   { "nh", ":nohlsearch<CR>" },
   { "mp", ":MarkdownPreviewToggle<CR>" },
   { "ca", ":Lspsaga code_action<CR>" },
   { "rn", ":Lspsaga rename<CR>" },
   {
      "ff",
      function()
         telescope_last = 0
         require("telescope.builtin").find_files({
            hidden = true,
            no_ignore = false,
         })
      end,
   },
   { "fh", ":lua telescope_last=0 require('telescope.builtin').help_tags()<CR>" },
   { "gs", ":lua telescope_last=1 require('telescope.builtin').git_status()<CR>" },
   { "ls", ":Telescope buffers<CR>" },
   { "fb", ":lua telescope_last=0 require('telescope.builtin').current_buffer_fuzzy_find()<CR>" },
   { "fs", helpers.telescopeResume },
   { "fS", helpers.telescopeCleanResume },
   { "mm", ':lua require("harpoon.mark").add_file()<CR>' },
   { "gt", ":Gitsigns toggle_deleted<CR>" },
   { "gn", ":Gitsigns next_hunk<CR>" },
   { "gp", ":Gitsigns prev_hunk<CR>" },
   { "ga", ":Gitsigns stage_hunk<CR>" },
   { "gx", ":Gitsigns reset_hunk<CR>" },
   { "rr", ":MdEvalClean<CR>" },
   { "sv", ":vsplit<CR>" },
   { "sh", ":split<CR>" },
   { "tx", ":tabclose<CR>" },
   { "tn", ":tabn<CR>" },
   { "tc", ":tabnew<CR>" },
   { "tp", ":tabp<CR>" },
   { "rs", ":LspRestart<CR>" },
   { "oe", ":lua vim.diagnostic.open_float()<CR>" },
   { "gh", ':lua require("neogit").open()<CR>' },
   { "fm", helpers.showManPage },
   { "x", helpers.execute_current_file },
   { "ol", ":Outline<CR>" },
}

local normal_mode_keymaps = {
   { "<C-a>", helpers.buildProject },
   { "<C-s>", helpers.runProject },
   { "<C-S-s>", helpers.selectProgramForCwd },
   { "<C-d>", helpers.runProjectWasm },
   { "<C-f>", helpers.cleanProject },
   { "K", helpers.manOrHoverDoc },
   { "gr", helpers.references },
   { "<C-q>", helpers.custom_tabclose },
   { "m", ":MaximizerToggle!<CR>" },
   { "m", ":MaximizerToggle!<CR>" },
   { "z", ":ToggleTerm<CR>" },
   { "J", "mzJ`z" },
   -- {
   --   "ss",
   --   function()
   --     require("persistence").load()
   --   end,
   -- },
   {
      "sl",
      function()
         require("persistence").select()
      end,
   },
   -- {
   --   "sL",
   --   function()
   --     require("persistence").load({ last = true })
   --   end,
   -- },
   {
      "sd",
      function()
         require("persistence").stop()
      end,
   },

   { "<", ":-tabmove<CR>" },
   { ">", ":+tabmove<CR>" },
   { "gf", ":Lspsaga lsp_finder<CR>" },
   { "gd", ":Lspsaga peek_definition<CR>" },
   { "gD", ":Lspsaga goto_definition<CR>" },
   { "gn", helpers.followWikiLinkOrGotoDefinition },
   { "gi", ":lua vim.lsp.buf.implementation()<CR>" },
   { "[d", ":Lspsaga diagnostic_jump_prev<CR>" },
   { "]d", ":Lspsaga diagnostic_jump_next<CR>" },
   { "<C-n>", ":cnext<CR>" },
   { "<C-p>", ":cprev<CR>" },
   { "<M-n>", ":lnext<CR>" },
   { "<M-p>", ":lprev<CR>" },
   {
      "<M-o>",

      function()
         if vim.fn.tabpagenr() > 1 then
            vim.cmd.tabprevious()
         end
      end,
   },
   {
      "<M-i>",
      function()
         if vim.fn.tabpagenr() < vim.fn.tabpagenr("$") then
            vim.cmd.tabnext()
         end
      end,
   },

   { "<C-e>", ':lua require("harpoon.ui").toggle_quick_menu()<CR>' },
   { "<C-t>", ":tabnew<CR>" },
   { "<C-S-T>", ":tab split<CR>" },
   { "<C-1>", "1gt<CR>" },
   { "<C-2>", "2gt<CR>" },
   { "<C-3>", "3gt<CR>" },
   { "<C-4>", "4gt<CR>" },
   { "<C-5>", "5gt<CR>" },
   { "<C-6>", "6gt<CR>" },
   { "<C-7>", "7gt<CR>" },
}

local keymaps_with_mode = {
   { "x", "p", '"_dP' },
   { "v", "J", ":m '>+1<CR>gv=gv" },
   { "v", "K", ":m '<-2<CR>gv=gv" },
   { "v", "<leader>y", '"+y' },
   {
      { "i", "s" },
      "<M-l>",
      function()
         require("luasnip").jump(1)
      end,
   },
   {
      { "i", "s" },
      "<M-h>",
      function()
         require("luasnip").jump(-1)
      end,
   },
}

for _, map in pairs(normal_mode_leader_keymaps) do
   vim.keymap.set("n", "<leader>" .. map[1], map[2])
end

for _, map in pairs(normal_mode_keymaps) do
   vim.keymap.set("n", map[1], map[2])
end

for _, map in pairs(keymaps_with_mode) do
   vim.keymap.set(map[1], map[2], map[3])
end
