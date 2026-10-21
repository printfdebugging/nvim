-----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

local options = {
   relativenumber = false,
   number = true,
   fixendofline = false,
   ruler = false,
   cmdheight = 1,
   background = "dark",
   fillchars = "fold: ",
   tabstop = 3,
   shiftwidth = 3,
   expandtab = true,
   autoindent = true,
   -- A statement under "case x: {" lines up with the case label, not with the brace.
   cinoptions = "l1",
   syntax = "on",
   wrap = false,
   ignorecase = true,
   smartcase = true,
   cursorline = false,
   termguicolors = true,
   signcolumn = "yes",
   backspace = "indent,eol,start",
   splitright = true,
   splitbelow = true,
   pumheight = 12,
   helpheight = 25,
   conceallevel = 0,
   guicursor = "a:block",
   hlsearch = true,
   incsearch = true,
   scrolloff = 0,
   updatetime = 50,
   scroll = 4,
   showtabline = 0,
   concealcursor = "ncv",
   laststatus = 3,
   formatprg = "par w78",
   splitkeep = "screen",
   swapfile = false,
   equalalways = true,
   list = false,
   listchars = "tab:│⋅,space:⋅,trail:·",
   statuscolumn = "%s%=%{%(&number || &relativenumber) ? '%l   ' : ''%}",
}

local globals = {
   nobackup = true,
   nowritebackup = true,
   mapleader = " ",
   editorconfig_max_line_length = 100,
   c_syntax_for_h = true,
}

vim.opt.fillchars = { eob = " " }
vim.opt.clipboard:append("unnamedplus")

for key, value in pairs(options) do
   vim.opt[key] = value
end

for key, value in pairs(globals) do
   vim.g[key] = value
end
