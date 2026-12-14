-- The panel of an image in a help file: a small window that lists the parts of the image's link,
-- one to a row, and changes them. A right click on an image opens it, and so does K on the row of
-- an image link:
--
--    file     court.png
--    side     left  center  right
--    cellw    -  26  +   columns  x
--    cellh    -   .  +   rows
--    width    -   .  +   pixels
--    height   -   .  +   pixels
--             open image
--
-- Each row is one attribute of the link. A click on - or + steps a size, a click on a size asks for
-- a new one, and a click on x takes the attribute out of the link. A side taken out is the side the
-- image has without a word. In the panel, h and l step the size or the side on the cursor's row, x
-- clears it, Enter asks for a size or opens the image, and q or Esc closes the panel. Each change
-- is written to the link at once, so the image takes it while the panel stays open.

local M = {}

local namespace = vim.api.nvim_create_namespace("help_image_panel")
local KEY_WIDTH = 9
local PAD = 1

-- The sizes a link can give, in the order the panel lists them and the link writes them, with the
-- step of one click on - or + and the unit they count.
local sizes = {
	{ key = "cellw", step = 1, unit = "columns" },
	{ key = "cellh", step = 1, unit = "rows" },
	{ key = "width", step = 10, unit = "pixels" },
	{ key = "height", step = 10, unit = "pixels" },
}
local size_keys = { cellw = true, cellh = true, width = true, height = true }
local sides = { "left", "center", "right" }

-- The panel that is open: its window and buffer, the note and window it belongs to, the row of the
-- link, and the kind of each of its rows. One panel is open at a time.
local panel = nil

local function set_highlights()
	local links = {
		HelpImagePanelKey = "Comment",
		HelpImagePanelValue = "Normal",
		HelpImagePanelUnset = "Comment",
		HelpImagePanelButton = "Special",
		HelpImagePanelChoice = "Comment",
		HelpImagePanelChosen = "PmenuSel",
	}
	for name, link in pairs(links) do
		vim.api.nvim_set_hl(0, name, { link = link, default = true })
	end
end

-- The parts of a link's text: the image name, its sizes, its side word and any other words, which
-- are kept as they are.
local function parse(inner)
	local link = { words = {} }
	for word in inner:gmatch("%S+") do
		local key, value = word:match("^(%a+)=(%d+)$")
		if not link.name then
			link.name = word
		elseif key and size_keys[key] then
			link[key] = tonumber(value)
		elseif vim.list_contains(sides, word) then
			link.side = word
		else
			table.insert(link.words, word)
		end
	end
	return link
end

local function compose(link)
	local words = { link.name }
	for _, size in ipairs(sizes) do
		if link[size.key] then
			table.insert(words, size.key .. "=" .. link[size.key])
		end
	end
	if link.side then
		table.insert(words, link.side)
	end
	vim.list_extend(words, link.words)
	return table.concat(words, " ")
end

-- The link on the panel's row of the note, with the columns of its two bars counted from one.
local function read_link()
	local line = vim.api.nvim_buf_get_lines(panel.note, panel.row - 1, panel.row, false)[1] or ""
	local first, last, inner = line:find("|([^|]+)|")
	if not first then
		return nil
	end
	return parse(inner), first, last
end

-- The box drawn for the link on the panel's row, if the image stands in one.
local function box_of_link()
	local _, boxes = require("config.core.helpbox").snapshot(panel.note)
	for _, box in ipairs(boxes) do
		if box.link == panel.row then
			return box
		end
	end
end

local function close()
	if not panel then
		return
	end
	local closing = panel
	panel = nil
	if vim.api.nvim_win_is_valid(closing.win) then
		vim.api.nvim_win_close(closing.win, true)
	end
	if vim.api.nvim_buf_is_valid(closing.buf) then
		vim.api.nvim_buf_delete(closing.buf, { force = true })
	end
	require("volt.state")[closing.buf] = nil
end

local redraw

-- Writes the link back into the note, from the note's own window, so the boxes and the images of
-- the note follow the change as they follow an edit there.
local function write(link)
	local _, first, last = read_link()
	if not first then
		close()
		return
	end
	local text = compose(link)
	vim.api.nvim_win_call(panel.note_win, function()
		vim.api.nvim_buf_set_text(panel.note, panel.row - 1, first, panel.row - 1, last - 1, { text })
		vim.api.nvim_exec_autocmds("TextChanged", { buffer = panel.note })
	end)
	-- The box takes its new size once the note is laid out, so the panel is drawn after that.
	vim.defer_fn(function()
		if panel then
			redraw()
		end
	end, 50)
	redraw()
end

-- The size a step starts from when the link gives none: the size of the box as it is drawn.
local function drawn_size(key)
	local box = box_of_link()
	if not box then
		return nil
	end
	local rows = box.last - box.first + 1 - require("config.core.helpbox").spare_rows(box.side)
	local cell = require("snacks").image.terminal.size()
	local drawn = { cellw = box.width, cellh = rows, width = box.width * cell.cell_width, height = rows * cell.cell_height }
	return drawn[key]
end

local function ask_size(key)
	local link = read_link()
	if not link then
		return
	end
	vim.ui.input({ prompt = key .. ": ", default = link[key] and tostring(link[key]) or "" }, function(answer)
		if answer == nil or not panel then
			return
		end
		local number = tonumber(answer)
		link[key] = number and number >= 1 and math.floor(number) or nil
		write(link)
	end)
end

local function step_size(key, direction)
	local link = read_link()
	if not link then
		return
	end
	local value = link[key] or drawn_size(key)
	if not value then
		ask_size(key)
		return
	end
	local step = 1
	for _, size in ipairs(sizes) do
		if size.key == key then
			step = size.step
		end
	end
	link[key] = math.max(1, value + direction * step)
	write(link)
end

-- The side the image stands on now, as its link names it, or as its box is drawn without a word.
local function current_side(link)
	if link.side then
		return link.side
	end
	local box = box_of_link()
	if box then
		return box.side == "centre" and "center" or box.side
	end
end

-- A side that an image takes without a word in its link is written as no word.
local function choose_side(side)
	local link = read_link()
	if not link then
		return
	end
	local helpbox = require("config.core.helpbox")
	local sized = helpbox.sized({ cell_width = link.cellw, cell_height = link.cellh, pixel_width = link.width, pixel_height = link.height })
	local plain = sized and "left" or "center"
	link.side = side ~= plain and side or nil
	write(link)
end

-- Takes the attribute of a row of the panel out of the link.
local function clear(kind)
	local link = read_link()
	if not link then
		return
	end
	if kind.kind == "size" then
		link[kind.key] = nil
	elseif kind.kind == "side" then
		link.side = nil
	else
		return
	end
	write(link)
end

local function step_side(direction)
	local link = read_link()
	if not link then
		return
	end
	local at = 1
	for index, side in ipairs(sides) do
		if side == current_side(link) then
			at = index
		end
	end
	choose_side(sides[math.max(1, math.min(#sides, at + direction))])
end

local function open_image()
	local link = read_link()
	if not link then
		return
	end
	local path = vim.fs.joinpath(vim.fs.dirname(vim.api.nvim_buf_get_name(panel.note)), "assets", link.name)
	local note_win = panel.note_win
	close()
	vim.api.nvim_set_current_win(note_win)
	require("config.core.helpbox").open_image(path)
end

local function key_cell(key)
	return { string.rep(" ", PAD) .. key .. string.rep(" ", KEY_WIDTH - #key), "HelpImagePanelKey" }
end

-- The rows of the panel, as volt draws them: each row a list of { text, highlight, action }, and
-- the kind of each row, which the keys of the panel act on.
local function rows()
	local link = read_link()
	if not link then
		return {}, {}
	end
	local lines, kinds = {}, {}
	table.insert(lines, { key_cell("file"), { link.name, "HelpImagePanelValue", open_image } })
	table.insert(kinds, { kind = "open" })

	if panel.gallery then
		table.insert(lines, { key_cell("size"), { "set by its gallery", "HelpImagePanelUnset" } })
		table.insert(kinds, { kind = "none" })
	else
		local side_line = { key_cell("side") }
		local chosen = current_side(link)
		for index, side in ipairs(sides) do
			if index > 1 then
				table.insert(side_line, { "  " })
			end
			local highlight = side == chosen and "HelpImagePanelChosen" or "HelpImagePanelChoice"
			table.insert(side_line, {
				side,
				highlight,
				function()
					choose_side(side)
				end,
			})
		end
		local side_kind = { kind = "side" }
		if link.side then
			table.insert(side_line, { "   " })
			table.insert(side_line, {
				"x",
				"HelpImagePanelButton",
				function()
					clear(side_kind)
				end,
			})
		end
		table.insert(lines, side_line)
		table.insert(kinds, side_kind)

		for _, size in ipairs(sizes) do
			local value = link[size.key]
			local shown = value and tostring(value) or "."
			local line = {
				key_cell(size.key),
				{
					"-",
					"HelpImagePanelButton",
					function()
						step_size(size.key, -1)
					end,
				},
				{ "  " .. string.rep(" ", math.max(0, 4 - #shown)) },
				{
					shown,
					value and "HelpImagePanelValue" or "HelpImagePanelUnset",
					function()
						ask_size(size.key)
					end,
				},
				{ "  " },
				{
					"+",
					"HelpImagePanelButton",
					function()
						step_size(size.key, 1)
					end,
				},
				{ "   " .. size.unit .. string.rep(" ", 7 - #size.unit), "HelpImagePanelUnset" },
			}
			local size_kind = { kind = "size", key = size.key }
			if value then
				table.insert(line, { "  " })
				table.insert(line, {
					"x",
					"HelpImagePanelButton",
					function()
						clear(size_kind)
					end,
				})
			end
			table.insert(lines, line)
			table.insert(kinds, size_kind)
		end
	end

	table.insert(lines, { { string.rep(" ", PAD + KEY_WIDTH) }, { "open image", "HelpImagePanelButton", open_image } })
	table.insert(kinds, { kind = "open" })
	return lines, kinds
end

redraw = function()
	if not panel or not vim.api.nvim_buf_is_valid(panel.buf) then
		return
	end
	local _, kinds = rows()
	if #kinds == 0 then
		close()
		return
	end
	panel.kinds = kinds
	vim.bo[panel.buf].modifiable = true
	vim.api.nvim_buf_clear_namespace(panel.buf, namespace, 0, -1)
	local volt = require("volt")
	volt.gen_data({
		{
			buf = panel.buf,
			ns = namespace,
			xpad = 0,
			layout = {
				{
					name = "link",
					lines = function()
						return (rows())
					end,
				},
			},
		},
	})
	volt.run(panel.buf, { h = #kinds, w = panel.width })
end

local function set_keys(buf)
	local function on_row(action)
		return function()
			local kind = panel and panel.kinds[vim.api.nvim_win_get_cursor(0)[1]]
			if kind then
				action(kind)
			end
		end
	end
	local function step(direction)
		return on_row(function(kind)
			if kind.kind == "size" then
				step_size(kind.key, direction)
			elseif kind.kind == "side" then
				step_side(direction)
			end
		end)
	end

	local options = { buffer = buf, nowait = true }
	vim.keymap.set("n", "h", step(-1), options)
	vim.keymap.set("n", "-", step(-1), options)
	vim.keymap.set("n", "l", step(1), options)
	vim.keymap.set("n", "+", step(1), options)
	vim.keymap.set(
		"n",
		"<CR>",
		on_row(function(kind)
			if kind.kind == "size" then
				ask_size(kind.key)
			elseif kind.kind == "open" then
				open_image()
			end
		end),
		options
	)
	vim.keymap.set("n", "x", on_row(clear), options)
	vim.keymap.set("n", "q", close, options)
	vim.keymap.set("n", "<Esc>", close, options)
end

-- Opens the panel of the link on a row of a note, with its top left corner at a screen cell
-- counted from one.
local function open(note, note_win, row, gallery, screen_row, screen_col)
	close()
	set_highlights()
	local buf = vim.api.nvim_create_buf(false, true)
	panel = { buf = buf, note = note, note_win = note_win, row = row, gallery = gallery, kinds = {} }

	local link = read_link()
	local lines, kinds = rows()
	if not link or #kinds == 0 then
		close()
		return false
	end
	local width = 0
	for _, line in ipairs(lines) do
		local length = 0
		for _, chunk in ipairs(line) do
			length = length + vim.fn.strwidth(chunk[1])
		end
		width = math.max(width, length + PAD)
	end
	-- Room for the x of an attribute that is given later.
	panel.width = width + 3

	-- The panel opens under the cell, or above it when the screen ends first.
	local height = #kinds
	local top = screen_row
	if top + height + 2 > vim.o.lines - vim.o.cmdheight then
		top = math.max(0, screen_row - height - 3)
	end
	local left = math.max(0, math.min(screen_col - 1, vim.o.columns - width - 2))
	panel.win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		row = top,
		col = left,
		width = width,
		height = height,
		style = "minimal",
		border = "rounded",
		title = " image ",
	})
	vim.wo[panel.win].cursorline = true

	require("volt.events").add(buf)
	set_keys(buf)
	redraw()
	vim.api.nvim_create_autocmd("WinLeave", {
		buffer = buf,
		once = true,
		callback = function()
			vim.schedule(close)
		end,
	})
	return true
end

-- A right click on an image opens its panel. Returns false for a click anywhere else.
function M.open_at_mouse()
	local note, row, col, mouse = require("config.core.helpbox").mouse_cell()
	if not note or vim.bo[note].filetype ~= "help" then
		return false
	end
	local link = require("config.core.helpimages").link_at(note, row, col)
	if not link then
		return false
	end
	return open(note, mouse.winid, link.row, link.gallery, mouse.screenrow, mouse.screencol)
end

-- K on the row of an image link opens its panel under the cursor. Returns false on any other row.
function M.open_at_cursor()
	local win = vim.api.nvim_get_current_win()
	local note = vim.api.nvim_get_current_buf()
	local cursor = vim.api.nvim_win_get_cursor(win)
	-- No image covers a column left of the window, so only a link on the row is found.
	local link = require("config.core.helpimages").link_at(note, cursor[1], -1)
	if not link then
		return false
	end
	local position = vim.fn.screenpos(win, cursor[1], cursor[2] + 1)
	return open(note, win, link.row, link.gallery, position.row, position.col)
end

return M
