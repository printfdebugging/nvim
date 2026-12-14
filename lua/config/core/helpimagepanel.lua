-- The panel of an image in a help file: a small menu that lists the attributes of the image's
-- link, one to a row, and changes them. A right click on an image opens it, and so does K on the
-- row of an image link:
--
--     ( court.png )
--     beside the text, on the left, 26 x 9 cells
--
--     side     ( left ) ( center ) ( right )
--     cellw    ( - )   26  ( + )  columns   x
--     cellh    ( - )  auto ( + )  rows
--     width    ( - )  auto ( + )  pixels
--     height   ( - )  auto ( + )  pixels
--
--     ( open image )
--
-- Each row is one attribute of the link. A click on - or + steps a size, a click on a size asks for
-- a new one, a click on a side moves the image there, and a click on x takes the attribute out of
-- the link. A side taken out is the side the image has without a word. On the keyboard, j and k
-- move between the rows, h and l step the size or the side of the row, x clears it, Enter asks
-- for a size or opens the image, and q or Esc closes the panel. Each change is written to the link
-- at once, so the image follows it while the panel stays open.

local M = {}

local namespace = vim.api.nvim_create_namespace("help_image_panel")

-- Nerd Font glyphs: the round ends of a pill, and the icons of the buttons.
local glyph = {
	left_end = "\u{E0B6}",
	right_end = "\u{E0B4}",
	image = "\u{F02E9}",
	open = "\u{F03CC}",
	clear = "\u{F0156}",
	minus = "\u{F068}",
	plus = "\u{F067}",
	row = "\u{258E}",
}

-- The sizes a link can give, in the order the panel lists them and the link writes them, with the
-- step of one click on - or +, the unit they count and the colour of their name.
local sizes = {
	{ key = "cellw", step = 1, unit = "columns", accent = "Cyan" },
	{ key = "cellh", step = 1, unit = "rows", accent = "Cyan" },
	{ key = "width", step = 10, unit = "pixels", accent = "Green" },
	{ key = "height", step = 10, unit = "pixels", accent = "Green" },
}
local size_keys = { cellw = true, cellh = true, width = true, height = true }
local sides = { "left", "center", "right" }
local KEY_WIDTH = 9

-- The panel that is open: its window and buffer, the note and window it belongs to, the row of the
-- link, the kind of each of its rows, the clickable parts of each row and the part under the mouse.
-- One panel is open at a time.
local panel = nil

local function color(group, attribute)
	return vim.api.nvim_get_hl(0, { name = group, link = false })[attribute]
end

-- The colours come from the colorscheme each time the panel opens: the accents from the
-- diagnostics, the pills from the selected tab and the selection.
local function set_highlights()
	local text = color("TabLineSel", "fg") or color("Normal", "fg")
	local pill = color("TabLineSel", "bg") or color("CursorLine", "bg")
	local hover = color("Visual", "bg") or pill
	local dark = color("TabLineFill", "bg") or color("Normal", "bg") or 0
	local dim = color("Comment", "fg")
	local accents = {
		Blue = color("DiagnosticInfo", "fg"),
		Cyan = color("DiagnosticHint", "fg"),
		Green = color("DiagnosticOk", "fg"),
		Yellow = color("DiagnosticWarn", "fg"),
		Red = color("DiagnosticError", "fg"),
	}

	local groups = {
		HelpImagePanelPill = { fg = text, bg = pill },
		HelpImagePanelPillEnd = { fg = pill },
		HelpImagePanelHover = { fg = text, bg = hover, bold = true },
		HelpImagePanelHoverEnd = { fg = hover },
		HelpImagePanelValue = { fg = text, bold = true },
		HelpImagePanelDim = { fg = dim, italic = true },
		HelpImagePanelBorder = { fg = dim },
	}
	for name, accent in pairs(accents) do
		groups["HelpImagePanelKey" .. name] = { fg = accent, bold = true }
		groups["HelpImagePanelOn" .. name] = { fg = dark, bg = accent, bold = true }
		groups["HelpImagePanelOn" .. name .. "End"] = { fg = accent }
	end
	for name, highlight in pairs(groups) do
		vim.api.nvim_set_hl(0, name, highlight)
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
	vim.o.mousemoveevent = closing.mousemoveevent
	if vim.api.nvim_win_is_valid(closing.win) then
		vim.api.nvim_win_close(closing.win, true)
	end
	if vim.api.nvim_buf_is_valid(closing.buf) then
		vim.api.nvim_buf_delete(closing.buf, { force = true })
	end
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
	redraw()
	-- The box takes its new size once the note is laid out, so the panel is drawn again after that.
	vim.defer_fn(function()
		if panel then
			redraw()
		end
	end, 50)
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

-- A pill: text between two round ends, all of it one clickable part. Its colours follow its state:
-- the accent when it is the chosen one, a lighter fill under the mouse, and the plain fill else.
local function pill(text, id, action, chosen_accent)
	local body, ends = "HelpImagePanelPill", "HelpImagePanelPillEnd"
	if chosen_accent then
		body, ends = "HelpImagePanelOn" .. chosen_accent, "HelpImagePanelOn" .. chosen_accent .. "End"
	elseif panel.hovered == id then
		body, ends = "HelpImagePanelHover", "HelpImagePanelHoverEnd"
	end
	return {
		{ glyph.left_end, ends, action, id },
		{ text, body, action, id },
		{ glyph.right_end, ends, action, id },
	}
end

-- A clickable icon without a pill, as the x that clears a row.
local function icon(text, accent, id, action)
	local highlight = panel.hovered == id and "HelpImagePanelOn" .. accent or "HelpImagePanelKey" .. accent
	return { { " " .. text .. " ", highlight, action, id } }
end

local function key_cell(row_index, key, accent)
	local marker = panel.cursor_row == row_index and glyph.row or " "
	return {
		{ marker, "HelpImagePanelKey" .. accent },
		{ " " .. key .. string.rep(" ", KEY_WIDTH - #key), "HelpImagePanelKey" .. accent },
	}
end

-- What the box of the image is: where it stands and how many cells it takes.
local function describe(link)
	if panel.gallery then
		return "one of a gallery, which sets its size"
	end
	local box = box_of_link()
	if not box then
		return "drawn where its link is"
	end
	local rows = box.last - box.first + 1 - require("config.core.helpbox").spare_rows(box.side)
	local where = {
		left = "beside the text, on the left",
		right = "beside the text, on the right",
		centre = "on a line of its own",
	}
	return ("%s, %d x %d cells"):format(where[box.side] or link.side or "", box.width, rows)
end

-- The rows of the panel, each a list of chunks { text, highlight, action, id }, and the kind of each
-- row, which the keys of the panel act on.
local function rows()
	local link = read_link()
	if not link then
		return {}, {}
	end
	local lines, kinds = {}, {}
	local function add(kind, line)
		table.insert(lines, line)
		table.insert(kinds, kind)
		return #lines
	end
	local function join(...)
		local line = {}
		for _, part in ipairs({ ... }) do
			vim.list_extend(line, part)
		end
		return line
	end

	local title = {
		{ " " },
		{ glyph.left_end, "HelpImagePanelOnYellowEnd", open_image, "title" },
		{ glyph.image .. "  " .. link.name, "HelpImagePanelOnYellow", open_image, "title" },
		{ glyph.right_end, "HelpImagePanelOnYellowEnd", open_image, "title" },
	}
	add({ kind = "open" }, title)
	add({ kind = "none" }, { { "  " .. describe(link), "HelpImagePanelDim" } })
	add({ kind = "none" }, { { "" } })

	if not panel.gallery then
		local index = #lines + 1
		local side_kind = { kind = "side" }
		local chosen = current_side(link)
		local line = key_cell(index, "side", "Blue")
		for number, side in ipairs(sides) do
			if number > 1 then
				table.insert(line, { " " })
			end
			vim.list_extend(
				line,
				pill(" " .. side .. " ", "side-" .. side, function()
					choose_side(side)
				end, side == chosen and "Blue" or nil)
			)
		end
		if link.side then
			table.insert(line, { " " })
			vim.list_extend(
				line,
				icon(glyph.clear, "Red", "clear-side", function()
					clear(side_kind)
				end)
			)
		end
		add(side_kind, line)

		for _, size in ipairs(sizes) do
			index = #lines + 1
			local size_kind = { kind = "size", key = size.key }
			local value = link[size.key]
			local shown = value and tostring(value) or "auto"
			local padding = math.max(0, 6 - vim.fn.strwidth(shown))
			local left_pad = math.floor(padding / 2)
			local line = join(
				key_cell(index, size.key, size.accent),
				pill(" " .. glyph.minus .. " ", size.key .. "-minus", function()
					step_size(size.key, -1)
				end),
				{
					{ string.rep(" ", left_pad + 1) },
					{
						shown,
						value and "HelpImagePanelValue" or "HelpImagePanelDim",
						function()
							ask_size(size.key)
						end,
						size.key .. "-value",
					},
					{ string.rep(" ", padding - left_pad + 1) },
				},
				pill(" " .. glyph.plus .. " ", size.key .. "-plus", function()
					step_size(size.key, 1)
				end),
				{ { "  " .. size.unit .. string.rep(" ", 8 - #size.unit), "HelpImagePanelDim" } }
			)
			if value then
				vim.list_extend(
					line,
					icon(glyph.clear, "Red", size.key .. "-clear", function()
						clear(size_kind)
					end)
				)
			end
			add(size_kind, line)
		end
	end

	add({ kind = "none" }, { { "" } })
	local open_index = #lines + 1
	add({ kind = "open" }, join({ { panel.cursor_row == open_index and glyph.row or " ", "HelpImagePanelKeyYellow" }, { " " } }, pill(" " .. glyph.open .. "  open image ", "open", open_image)))
	local hint = panel.gallery and "  enter open   q close" or "  j k move   h l step   x clear   enter edit   q close"
	add({ kind = "none" }, { { hint, "HelpImagePanelDim" } })
	return lines, kinds
end

-- Draws the rows over the blank lines of the panel's buffer, and records where each clickable part
-- of a row starts and ends, in screen columns.
redraw = function()
	if not panel or not vim.api.nvim_buf_is_valid(panel.buf) then
		return
	end
	local lines, kinds = rows()
	if #kinds == 0 then
		close()
		return
	end
	panel.kinds = kinds
	panel.clickables = {}
	vim.api.nvim_buf_clear_namespace(panel.buf, namespace, 0, -1)
	for row, line in ipairs(lines) do
		local chunks, parts, col = {}, {}, 0
		for _, chunk in ipairs(line) do
			local width = vim.fn.strwidth(chunk[1])
			table.insert(chunks, { chunk[1], chunk[2] })
			if chunk[3] then
				table.insert(parts, { first = col, last = col + width - 1, action = chunk[3], id = chunk[4] })
			end
			col = col + width
		end
		panel.clickables[row] = parts
		vim.api.nvim_buf_set_extmark(panel.buf, namespace, row - 1, 0, { virt_text = chunks, virt_text_pos = "overlay" })
	end
end

-- The clickable part under the mouse, when the mouse is over the panel.
local function part_under_mouse()
	local mouse = vim.fn.getmousepos()
	if mouse.winid ~= panel.win or mouse.line == 0 then
		return nil, mouse
	end
	for _, part in ipairs(panel.clickables[mouse.line] or {}) do
		if mouse.column - 1 >= part.first and mouse.column - 1 <= part.last then
			return part, mouse
		end
	end
	return nil, mouse
end

-- A click of any count on a part runs it once, as quick clicks are each a click of their own. A
-- click outside the panel closes it and goes on to where it landed.
local function click()
	if not panel then
		return
	end
	local part, mouse = part_under_mouse()
	if mouse.winid ~= panel.win then
		close()
		vim.api.nvim_feedkeys(vim.keycode("<LeftMouse>"), "n", false)
		return
	end
	if panel.kinds[mouse.line] and panel.kinds[mouse.line].kind ~= "none" then
		panel.cursor_row = mouse.line
		vim.api.nvim_win_set_cursor(panel.win, { mouse.line, 0 })
	end
	if part then
		part.action()
	end
	redraw()
end

local function hover()
	if not panel then
		return
	end
	local part = part_under_mouse()
	local id = part and part.id
	if id ~= panel.hovered then
		panel.hovered = id
		redraw()
	end
end

-- Moves the cursor to the next row that does something, in the given direction.
local function move(direction)
	local row = panel.cursor_row
	repeat
		row = row + direction
	until not panel.kinds[row] or panel.kinds[row].kind ~= "none"
	if panel.kinds[row] then
		panel.cursor_row = row
		vim.api.nvim_win_set_cursor(panel.win, { row, 0 })
		redraw()
	end
end

local function set_keys(buf)
	local function on_row(action)
		return function()
			local kind = panel and panel.kinds[panel.cursor_row]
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
	local function map(lhs, rhs)
		vim.keymap.set("n", lhs, rhs, { buffer = buf, nowait = true })
	end

	for _, lhs in ipairs({ "j", "<Down>", "<Tab>" }) do
		map(lhs, function()
			move(1)
		end)
	end
	for _, lhs in ipairs({ "k", "<Up>", "<S-Tab>" }) do
		map(lhs, function()
			move(-1)
		end)
	end
	for _, lhs in ipairs({ "h", "-", "<Left>" }) do
		map(lhs, step(-1))
	end
	for _, lhs in ipairs({ "l", "+", "<Right>" }) do
		map(lhs, step(1))
	end
	map("x", on_row(clear))
	map(
		"<CR>",
		on_row(function(kind)
			if kind.kind == "size" then
				ask_size(kind.key)
			elseif kind.kind == "open" then
				open_image()
			end
		end)
	)
	map("q", close)
	map("<Esc>", close)

	for _, count in ipairs({ "", "2-", "3-", "4-" }) do
		map("<" .. count .. "LeftMouse>", click)
		map("<" .. count .. "LeftDrag>", "<Nop>")
		map("<" .. count .. "LeftRelease>", "<Nop>")
	end
	map("<RightMouse>", close)
	map("<MouseMove>", hover)
end

-- The screen cell, counted from zero, where a panel of the given size stands beside the image: on
-- its right when the screen has room, else on its left, else under it. Without an area, the cell
-- given, counted from one.
local function beside_image(note_win, area, width, height, screen_row, screen_col)
	local columns, lines = vim.o.columns, vim.o.lines - vim.o.cmdheight
	local function clamp(row, col)
		return math.max(0, math.min(row, lines - height - 2)), math.max(0, math.min(col, columns - width - 2))
	end
	if not area then
		return clamp(screen_row, screen_col - 1)
	end
	local info = vim.fn.getwininfo(note_win)[1]
	local top = vim.fn.screenpos(note_win, area.row, 1).row
	if top == 0 then
		return clamp(screen_row, screen_col - 1)
	end
	local image_left = info.wincol - 1 + info.textoff + area.col
	local right = image_left + area.width + 1
	if right + width + 2 <= columns then
		return clamp(top - 2, right)
	end
	if image_left - width - 3 >= 0 then
		return clamp(top - 2, image_left - width - 3)
	end
	return clamp(top - 1 + area.height, image_left)
end

-- Opens the panel of a link of a note beside its image, or at a screen cell counted from one when
-- the image has no place of its own.
local function open(note, note_win, link, screen_row, screen_col)
	local row, gallery = link.row, link.gallery
	close()
	set_highlights()
	local buf = vim.api.nvim_create_buf(false, true)
	panel = {
		buf = buf,
		note = note,
		note_win = note_win,
		row = row,
		gallery = gallery,
		kinds = {},
		clickables = {},
		cursor_row = 1,
		mousemoveevent = vim.o.mousemoveevent,
	}

	local lines, kinds = rows()
	if #kinds == 0 then
		close()
		return false
	end
	-- The widest the rows get: the longest row now, and room for an x that a later change adds.
	local width = 0
	for _, line in ipairs(lines) do
		local length = 0
		for _, chunk in ipairs(line) do
			length = length + vim.fn.strwidth(chunk[1])
		end
		width = math.max(width, length)
	end
	width = width + 4
	local height = #kinds
	local blank = {}
	for _ = 1, height do
		table.insert(blank, string.rep(" ", width))
	end
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, blank)
	vim.bo[buf].modifiable = false
	vim.bo[buf].bufhidden = "wipe"

	local top, left = beside_image(note_win, link.area, width, height, screen_row, screen_col)
	vim.api.nvim_buf_set_name(buf, "image " .. buf)
	panel.win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		row = top,
		col = left,
		width = width,
		height = height,
		style = "minimal",
		border = "rounded",
	})
	vim.wo[panel.win].winhighlight = "FloatBorder:HelpImagePanelBorder,NormalFloat:Normal"
	vim.o.mousemoveevent = true

	set_keys(buf)
	redraw()
	move(1)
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
	return open(note, mouse.winid, link, mouse.screenrow, mouse.screencol)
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
	return open(note, win, link, position.row, position.col)
end

return M
