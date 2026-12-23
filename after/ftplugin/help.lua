-- The same width man pages are wrapped to, through MANWIDTH in the shell profile.
vim.bo.textwidth = 100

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

-- A list item that wraps while it is typed goes on under its text, after the marker: "-", "*" or
-- a number with "." or ")".
vim.opt_local.formatoptions:append("n")
vim.opt_local.formatlistpat = [[^\s*\([-*]\|\d\+[.)]\)\s\+]]
-- A line opened under a list item starts at its marker. The indent is set on new lines alone, so
-- typing a colon or a brace leaves the line where it is.
vim.opt_local.indentexpr = "v:lua.require'config.core.helpreflow'.indent(v:lnum - 1)"
vim.opt_local.indentkeys = "!^F,o,O"

-- Text beside an image box stays wrapped in the room the box leaves while it is typed, and a click
-- on an image opens its file in a split. Each key falls back to its usual action elsewhere.
local helpbox = require("config.core.helpbox")
local buf = vim.api.nvim_get_current_buf()
vim.bo[buf].formatexpr = "v:lua.require'config.core.helpbox'.formatexpr()"

vim.api.nvim_create_autocmd("TextChangedI", {
	buffer = buf,
	group = vim.api.nvim_create_augroup("HelpBox" .. buf, { clear = true }),
	callback = function(args)
		helpbox.on_text_changed(args.buf)
	end,
})

-- The cursor stands on the text beside a box. It moves over the rows that hold only an image in
-- normal mode, where the keys that edit are refused on them, and passes over them in insert mode.
helpbox.refuse_edits_on_images()
vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "InsertEnter" }, {
	buffer = buf,
	group = "HelpBox" .. buf,
	callback = function()
		helpbox.keep_cursor_off_hashes()
	end,
})

local function box_key(mode, lhs, handler)
	local fallback = vim.keycode(lhs)
	vim.keymap.set(mode, lhs, function()
		if not handler() then
			vim.api.nvim_feedkeys(fallback, "n", false)
		end
	end, { buffer = buf })
end

box_key("i", "<CR>", function()
	return helpbox.enter() or require("config.core.helpreflow").end_empty_item()
end)
box_key("n", "o", helpbox.open_below)
box_key("n", "O", helpbox.open_above)

-- After every change the boxes are checked: a box that lost lines or had lines put among its hashes
-- is laid out again at its size, and the hashes of an image whose link is gone go too.
vim.api.nvim_create_autocmd({ "TextChanged", "InsertLeave" }, {
	buffer = buf,
	group = "HelpBox" .. buf,
	callback = function(args)
		helpbox.check(args.buf)
	end,
})
helpbox.forget(buf)
helpbox.convert_dots(buf)
helpbox.check(buf)

-- nvim-autopairs maps Backspace in each buffer after this file runs, so the box's Backspace is
-- mapped on InsertEnter instead, and hands every other Backspace to the mapping it replaced.
vim.api.nvim_create_autocmd("InsertEnter", {
	buffer = buf,
	group = "HelpBox" .. buf,
	callback = function()
		local previous = vim.fn.maparg("<BS>", "i", false, true)
		if previous.desc == "help box backspace" then
			return
		end
		vim.keymap.set("i", "<BS>", function()
			if helpbox.backspace() then
				return
			end
			local keys = previous.callback and previous.expr == 1 and previous.callback() or vim.keycode("<BS>")
			vim.api.nvim_feedkeys(keys, "n", false)
		end, { buffer = buf, desc = "help box backspace" })
	end,
})
box_key("n", "<LeftMouse>", helpbox.click)
-- A right click on an image, or K on the row of its link, opens a panel that changes its link.
local panel = require("config.core.helpimagepanel")
box_key("n", "<RightMouse>", panel.open_at_mouse)
box_key("n", "K", panel.open_at_cursor)

vim.cmd("wincmd L")
