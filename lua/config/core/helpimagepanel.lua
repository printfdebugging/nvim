-- The panel of an image in a help file: a small menu at the top of the note's window, right of the
-- text, that lists the attributes of the image's link, one to a row, and changes them. A right
-- click on an image opens it, and so does K on the row of an image link:
--
--     [ image ]  court.png
--     beside the text, on the left, 26 x 9 cells
--
--     side      [ left ] [ center ] [ right ]
--     cellw     [ - |   26   | + ]  columns   x
--     cellh     [ - |  auto  | + ]  rows
--     width     [ - |  auto  | + ]  pixels
--     height    [ - |  auto  | + ]  pixels
--
--     [ open image (o) ]  [ close (q) ]
--
-- Each row is one attribute of the link. A click on - or + steps a size, a click on a size asks for
-- a new one, a click on a side moves the image there, and a click on x takes the attribute out of
-- the link. A side taken out is the side the image has without a word. On the keyboard, j and k
-- move between the rows, h and l step the size or the side of the row, x clears it, Enter asks
-- for a size, o opens the image, and q or Esc closes the panel. Each change is written to the link
-- at once, so the image follows it while the panel stays open.
--
-- The panel of a gallery names the gallery and the image under the click, and opens either of
-- them. It has two rows: the side of the whole gallery, a word in its link as for an image, and
-- cellh, the height of every row of images, which the panel writes to the gallery file. A row of
-- the file that sets a height of its own keeps it, and is changed in the file.

local attributes = require("config.core.helpattributes")

local M = {}

local namespace = vim.api.nvim_create_namespace("help_image_panel")

-- The mark in front of the row the cursor is on: a left one-quarter block.
local ROW_MARK = "\u{258E}"

-- The sizes a link can give, in the order the panel lists them and the link writes them, with the
-- step of one click on - or +, the unit they count and the colour of their name.
local sizes = {
	{ key = "cellw", step = 1, unit = "columns", accent = "Cyan" },
	{ key = "cellh", step = 1, unit = "rows", accent = "Cyan" },
	{ key = "width", step = 10, unit = "pixels", accent = "Green" },
	{ key = "height", step = 10, unit = "pixels", accent = "Green" },
}
local size_keys = { cellw = true, cellh = true, width = true, height = true }
-- The one size of a gallery: the height of its rows, kept in the gallery file.
local gallery_sizes = { { key = "cellh", step = 1, unit = "rows", accent = "Cyan" } }
local sides = { "left", "center", "right" }
local KEY_WIDTH = 9

-- The panel that is open: its window and buffer, the note and window it belongs to, the row of the
-- link, the kind of each of its rows, the clickable parts of each row and the part under the mouse.
-- One panel is open at a time.
local panel = nil

local function color(group, attribute)
	return vim.api.nvim_get_hl(0, { name = group, link = false })[attribute]
end

-- The colours come from the colorscheme each time the panel opens, from the groups the lazy.nvim
-- window is drawn with: the title from IncSearch, a button from CursorLine, the chosen button and
-- the button under the mouse from Visual, and the accents from the diagnostics.
local function set_highlights()
	local text = color("TabLineSel", "fg") or color("Normal", "fg")
	local button = color("CursorLine", "bg")
	local active = color("Visual", "bg") or button
	local dim = color("Comment", "fg")
	local accents = {
		Blue = color("DiagnosticInfo", "fg"),
		Cyan = color("DiagnosticHint", "fg"),
		Green = color("DiagnosticOk", "fg"),
		Yellow = color("DiagnosticWarn", "fg"),
		Red = color("DiagnosticError", "fg"),
	}

	local groups = {
		HelpImagePanelTitle = { link = "IncSearch" },
		HelpImagePanelName = { fg = text, bold = true },
		HelpImagePanelButton = { fg = text, bg = button },
		HelpImagePanelHover = { fg = text, bg = active },
		HelpImagePanelChosen = { fg = accents.Blue, bg = active, bold = true },
		HelpImagePanelClear = { fg = accents.Red },
		HelpImagePanelClearHover = { fg = accents.Red, bg = active, bold = true },
		HelpImagePanelStep = { fg = text, bg = active, bold = true },
		HelpImagePanelField = { fg = text, bg = button, bold = true },
		HelpImagePanelFieldDim = { fg = dim, bg = button, italic = true },
		HelpImagePanelDim = { fg = dim, italic = true },
		HelpImagePanelBorder = { fg = dim },
	}
	for name, accent in pairs(accents) do
		groups["HelpImagePanelKey" .. name] = { fg = accent, bold = true }
		groups["HelpImagePanelStepHover" .. name] = { fg = accent, bg = active, bold = true }
	end
	for name, highlight in pairs(groups) do
		vim.api.nvim_set_hl(0, name, highlight)
	end
end

-- The parts of a link's text: the image name, its sizes, its side word and any other words, which
-- are kept as they are.
local function parse(inner)
	local parsed = attributes.parse(inner)
	local link = { name = parsed.name, words = {} }
	for _, token in ipairs(parsed.tokens) do
		if size_keys[token.key] and token.value:match("^%d+$") then
			link[token.key] = tonumber(token.value)
		elseif not token.key and vim.list_contains(sides, token.value) then
			link.side = token.value
		else
			table.insert(link.words, token.raw)
		end
	end
	return link
end

local function compose(link)
	local words = { attributes.quote(link.name) }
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

-- The path of the gallery file of the panel's link.
local function gallery_path(link)
	return vim.fs.joinpath(vim.fs.dirname(vim.api.nvim_buf_get_name(panel.note)), "assets", link.name)
end

-- Draws the note and the panel again after a change, from the note's own window, so the boxes and
-- the images of the note follow it as they follow an edit there.
local function refresh(change)
	vim.api.nvim_win_call(panel.note_win, function()
		change()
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

-- Writes the link back into the note.
local function write(link)
	local _, first, last = read_link()
	if not first then
		close()
		return
	end
	refresh(function()
		vim.api.nvim_buf_set_text(panel.note, panel.row - 1, first, panel.row - 1, last - 1, { compose(link) })
	end)
end

-- The value of a size of the panel: from the gallery file for a gallery, else from the link.
local function size_value(link, key)
	if panel.gallery then
		local gallery = require("config.core.helpgallery").read(gallery_path(link))
		return gallery and gallery.height
	end
	return link[key]
end

-- Gives a size a new value, or with nil takes it out: into the gallery file for a gallery, else
-- into the link.
local function set_size(link, key, value)
	if panel.gallery then
		refresh(function()
			require("config.core.helpgallery").set_height(gallery_path(link), value)
		end)
		return
	end
	link[key] = value
	write(link)
end

-- The size a step starts from when the link gives none: the size of the box as it is drawn, or for
-- a gallery the height its rows take without one.
local function drawn_size(key)
	if panel.gallery then
		return require("config.core.helpgallery").ROW_HEIGHT
	end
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
	local value = size_value(link, key)
	vim.ui.input({ prompt = key .. ": ", default = value and tostring(value) or "" }, function(answer)
		if answer == nil or not panel then
			return
		end
		local number = tonumber(answer)
		set_size(link, key, number and number >= 1 and math.floor(number) or nil)
	end)
end

local function step_size(key, direction)
	local link = read_link()
	if not link then
		return
	end
	local value = size_value(link, key) or drawn_size(key)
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
	set_size(link, key, math.max(1, value + direction * step))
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

-- A side that an image takes without a word in its link is written as no word. A gallery without
-- one stands in the middle.
local function choose_side(side)
	local link = read_link()
	if not link then
		return
	end
	local helpbox = require("config.core.helpbox")
	local sized = helpbox.sized({ cell_width = link.cellw, cell_height = link.cellh, pixel_width = link.width, pixel_height = link.height })
	local plain = (sized and not panel.gallery) and "left" or "center"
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
		set_size(link, kind.key, nil)
	elseif kind.kind == "side" then
		link.side = nil
		write(link)
	end
end

-- Opens a file of the assets directory of the note in a split, and closes the panel: the image,
-- or with gallery the gallery file.
local function open_file(gallery)
	local link = read_link()
	local name = link and (gallery and link.name or panel.image or link.name)
	if not name then
		return
	end
	local path = vim.fs.joinpath(vim.fs.dirname(vim.api.nvim_buf_get_name(panel.note)), "assets", name)
	local note_win = panel.note_win
	close()
	vim.api.nvim_set_current_win(note_win)
	require("config.core.helpbox").open_image(path)
end

local function open_image()
	open_file(false)
end

local function open_gallery()
	open_file(true)
end

-- A button: its text in a block with a space on each side, one clickable part. The chosen one and
-- the one under the mouse are drawn in the colour of the selection.
local function button(text, id, action, chosen)
	local highlight = "HelpImagePanelButton"
	if chosen then
		highlight = "HelpImagePanelChosen"
	elseif panel.hovered == id then
		highlight = "HelpImagePanelHover"
	end
	return { { " " .. text .. " ", highlight, action, id } }
end

-- A size as one control with no gaps: - and + at its ends in the colour of the selection, lit in
-- the accent of the row under the mouse, and the value between them, which asks for a new one.
local function stepper(key, value, accent)
	local shown = value and tostring(value) or "auto"
	local width = 8
	local left = math.floor((width - #shown) / 2)
	local field = string.rep(" ", left) .. shown .. string.rep(" ", width - left - #shown)
	local function step(direction)
		return function()
			step_size(key, direction)
		end
	end
	local function end_highlight(id)
		return panel.hovered == id and "HelpImagePanelStepHover" .. accent or "HelpImagePanelStep"
	end
	local field_highlight = value and "HelpImagePanelField" or "HelpImagePanelFieldDim"
	if panel.hovered == key .. "-value" then
		field_highlight = "HelpImagePanelHover"
	end
	return {
		{ " - ", end_highlight(key .. "-minus"), step(-1), key .. "-minus" },
		{
			field,
			field_highlight,
			function()
				ask_size(key)
			end,
			key .. "-value",
		},
		{ " + ", end_highlight(key .. "-plus"), step(1), key .. "-plus" },
	}
end

-- The x that takes the attribute of a row out of the link.
local function clear_button(id, action)
	local highlight = panel.hovered == id and "HelpImagePanelClearHover" or "HelpImagePanelClear"
	return { { " x ", highlight, action, id } }
end

local function key_cell(row_index, key, accent)
	local marker = panel.cursor_row == row_index and ROW_MARK or " "
	return {
		{ marker, "HelpImagePanelKey" .. accent },
		{ " " .. key .. string.rep(" ", KEY_WIDTH - #key), "HelpImagePanelKey" .. accent },
	}
end

-- What the box of the image or the gallery is: where it stands and how many cells it takes.
local function describe(link)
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
	local kind = panel.gallery and "a gallery " or ""
	return ("%s%s, %d x %d cells"):format(kind, where[box.side] or link.side or "", box.width, rows)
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

	if panel.gallery then
		add({ kind = "open" }, {
			{ " " },
			{ " gallery ", "HelpImagePanelTitle", open_gallery, "title" },
			{ "  " .. link.name, "HelpImagePanelName", open_gallery, "title" },
		})
		if panel.image then
			add({ kind = "none" }, { { "  " .. panel.image, "HelpImagePanelName" } })
		end
	else
		add({ kind = "open" }, {
			{ " " },
			{ " image ", "HelpImagePanelTitle", open_image, "title" },
			{ "  " .. link.name, "HelpImagePanelName", open_image, "title" },
		})
	end
	add({ kind = "none" }, { { "  " .. describe(link), "HelpImagePanelDim" } })
	add({ kind = "none" }, { { "" } })

	do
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
				button(side, "side-" .. side, function()
					choose_side(side)
				end, side == chosen)
			)
		end
		if link.side then
			table.insert(line, { " " })
			vim.list_extend(
				line,
				clear_button("clear-side", function()
					clear(side_kind)
				end)
			)
		end
		add(side_kind, line)

		for _, size in ipairs(panel.gallery and gallery_sizes or sizes) do
			index = #lines + 1
			local size_kind = { kind = "size", key = size.key }
			local value = size_value(link, size.key)
			local line = join(key_cell(index, size.key, size.accent), stepper(size.key, value, size.accent), { { "  " .. size.unit .. string.rep(" ", 8 - #size.unit), "HelpImagePanelDim" } })
			if value then
				vim.list_extend(
					line,
					clear_button(size.key .. "-clear", function()
						clear(size_kind)
					end)
				)
			end
			add(size_kind, line)
		end
	end

	add({ kind = "none" }, { { "" } })
	local open_index = #lines + 1
	add(
		{ kind = "open" },
		join(
			{ { panel.cursor_row == open_index and ROW_MARK or " ", "HelpImagePanelKeyYellow" }, { " " } },
			(not panel.gallery or panel.image) and join(button("open image (o)", "open", open_image), { { "  " } }) or {},
			panel.gallery and join(button("edit gallery (e)", "edit", open_gallery), { { "  " } }) or {},
			button("close (q)", "close", function()
				vim.schedule(close)
			end)
		)
	)
	local hint = "  j k move   h l step   x clear   enter edit"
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
	map("o", open_image)
	map("e", function()
		if panel.gallery then
			open_gallery()
		end
	end)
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

-- Opens the panel of a link of a note beside its image, right of the text.
local function open(note, note_win, link)
	local row = link.row
	-- A gallery is known by its link, as K on the link row finds no image of it.
	local line = vim.api.nvim_buf_get_lines(note, row - 1, row, false)[1] or ""
	local gallery = link.gallery or line:sub(link.first + 2, link.last):match("^%S+%.gallery$") ~= nil
	close()
	set_highlights()
	local buf = vim.api.nvim_create_buf(false, true)
	panel = {
		buf = buf,
		note = note,
		note_win = note_win,
		row = row,
		gallery = gallery,
		image = link.image,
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

	-- The panel stands two cells right of the textwidth, where it covers no text, with its top on
	-- the first row of the image, or on the window's top row when the image starts above it. It
	-- moves up to fit in the window, and in a window too narrow for it it stands at the right edge.
	local info = vim.fn.getwininfo(note_win)[1]
	local image_top = vim.fn.screenpos(note_win, math.max(link.top, info.topline), 1).row
	local lowest = info.winrow - 1 + info.height - height - 2
	local top = math.max(info.winrow - 1, math.min(image_top > 0 and image_top - 1 or info.winrow - 1, lowest))
	local textwidth = vim.bo[note].textwidth > 0 and vim.bo[note].textwidth or 80
	local right_edge = info.wincol - 1 + info.width - width - 2
	local beside_text = info.wincol - 1 + info.textoff + textwidth + 2
	local left = math.max(0, math.min(beside_text, right_edge))
	vim.api.nvim_buf_set_name(buf, "image " .. buf)
	panel.win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		row = top,
		col = left,
		width = width,
		height = height,
		style = "minimal",
		border = "single",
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
	local note, row, _, mouse, screen_col = require("config.core.helpbox").mouse_cell()
	if not note or vim.bo[note].filetype ~= "help" then
		return false
	end
	local link = require("config.core.helpimages").link_at(note, row, screen_col)
	if not link then
		return false
	end
	return open(note, mouse.winid, link)
end

-- K on the row of an image link opens its panel under the cursor. Returns false on any other row.
function M.open_at_cursor()
	local win = vim.api.nvim_get_current_win()
	local note = vim.api.nvim_get_current_buf()
	local cursor = vim.api.nvim_win_get_cursor(win)
	-- The link on the row, and else the image drawn on the cell under the cursor, as on a row of a
	-- gallery or of a box in the middle.
	local images = require("config.core.helpimages")
	local screen_col = vim.fn.virtcol(".") - 1 - vim.fn.winsaveview().leftcol
	local link = images.link_at(note, cursor[1]) or images.link_at(note, cursor[1], screen_col)
	if not link then
		return false
	end
	return open(note, win, link)
end

return M
