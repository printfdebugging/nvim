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
	cmdheight = 0,
	background = "dark",
	fillchars = "fold: ",
	tabstop = 2,
	shiftwidth = 2,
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
	showtabline = 2,
	concealcursor = "ncv",
	laststatus = 0,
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

-- The MSYS2 clang64 toolchain goes ahead of older tools on PATH, such as a
-- clang-format 5.0 that cannot read a current .clang-format.
local msys2_clang64 = "C:/msys64/clang64/bin"
if vim.fn.has("win32") == 1 and vim.fn.isdirectory(msys2_clang64) == 1 then
	vim.env.PATH = msys2_clang64 .. ";" .. vim.env.PATH
end

-- Git Bash is the shell on Windows, with git and the Unix tools on its PATH.
-- Neovim keeps the flags of cmd.exe even when it takes bash from $SHELL.
local git_bash = "C:/Program Files/Git/bin/bash.exe"
if vim.fn.has("win32") == 1 and vim.fn.executable(git_bash) == 1 then
	vim.o.shell = '"' .. git_bash .. '"'
	vim.o.shellcmdflag = "-c"
	vim.o.shellquote = ""
	vim.o.shellxquote = ""
end
