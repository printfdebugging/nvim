-- The same width man pages are wrapped to, through MANWIDTH in the shell profile.
vim.bo.textwidth = 75

local options = {
   tabstop = 3,
   shiftwidth = 3,
   iskeyword = '@,48-57,_,192-255,-,.,!-~,^*,^|,^"',
   expandtab = true,
   rightleft = false,
}

-- Set these on this buffer and window alone. A global set would seed every buffer opened later
-- from it, and a source file would then take the help file's iskeyword, where a colon or a brace
-- counts as part of a word.
for key, value in pairs(options) do
   vim.opt_local[key] = value
end

vim.cmd("wincmd L")
