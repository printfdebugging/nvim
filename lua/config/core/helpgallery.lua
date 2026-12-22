-- A gallery of a help file: a file in the assets directory whose name ends in .gallery, linked
-- from the help file like an image, as |castles.gallery|. Each line of the file is a row of the
-- gallery, and names its images, in the same directory, with spaces between them:
--
--    cellh=8
--    castle1.png [cave.png link=https://example.org/caves/] ashrama.png
--    [court.png link=../court/ alt="The court at dusk"] cat.png cellh=12
--    [
--       "rock temple.png"
--       caption="Rock temple, second pass"
--    ]
--
-- An image in brackets has attributes after its name, as helpattributes describes: link, alt and
-- caption. A bracket may go over several lines and is one image of its row. A name with spaces
-- stands in quotes.
--
-- The images of a row are of one height, each as wide as that height makes it. A row is as high as
-- a field cellh=N outside the brackets on its line says. A row without one is as high as a line
-- holding only cellh=N says, anywhere in the file, or 10 cells. A row too wide for the room is made
-- lower. Empty lines are skipped. The gallery is drawn over a block of hashes under its link, as a
-- single image in the middle is. A word left or right in the link, as |castles.gallery left|,
-- stands the whole gallery on that side with text beside it, as it does for an image.
--
-- What cannot be read is skipped, and M.warn reports it with its line.

local attributes = require("config.core.helpattributes")

local M = {}

-- The height of a row in cells when its line does not set one, and the empty columns between the
-- images of a row.
M.ROW_HEIGHT = 10
M.GAP = 2

-- The columns of a textwidth a gallery may take on a side: all but the margins in the middle, and
-- on the left or the right as many as a box with text beside it.
function M.room(textwidth, side, margin)
	if side == "left" or side == "right" then
		return require("config.core.helpbox").widest(side, textwidth)
	end
	return textwidth - 2 * margin
end

-- The files read so far, each kept until its time or size on disk changes.
local read_files = {}

-- Reads the bracket that opens at a byte of text. Returns the name of its image, its fields, the
-- byte after the bracket and the problems in it, each { at, text }. A bracket that is not closed
-- before the next one or the end of the file ends with its first line.
local function read_bracket(text, open)
	local name
	local fields, problems = {}, {}
	local at = open + 1
	while true do
		at = text:find("%S", at)
		local char = at and text:sub(at, at)
		if not at or char == "[" then
			local stop = text:find("\n", open, true) or #text + 1
			if stop < (at or #text + 1) then
				-- Only the first line is the bracket's, so it is read again on its own.
				name, fields, at, problems = read_bracket(text:sub(1, stop - 1), open)
				return name, fields, stop, problems
			end
			table.insert(problems, { at = open, text = "a bracket is not closed" })
			return name, fields, at or #text + 1, problems
		elseif char == "]" then
			if not name then
				table.insert(problems, { at = open, text = "a bracket names no image" })
			end
			return name, fields, at + 1, problems
		end

		local start = at
		local token
		token, at = attributes.token(text, at, true, name == nil)
		if token.unclosed then
			table.insert(problems, { at = start, text = "a quote is not closed" })
		end
		if not name then
			name = token.value
		elseif not token.key then
			table.insert(problems, { at = start, text = ("%s is not a key=value field"):format(token.raw) })
		elseif not vim.list_contains(attributes.keys, token.key) then
			table.insert(problems, { at = start, text = ("an image has no attribute %s"):format(token.key) })
		else
			fields[token.key] = token.value
		end
	end
end

-- Parses the lines of a gallery file into what M.read returns, with height_lines, the numbers of
-- the lines holding only cellh=N, as keys.
local function parse(lines)
	local gallery = { rows = {}, images = {}, fields = {}, problems = {}, height_lines = {} }
	local text = table.concat(lines, "\n")
	local line, line_start = 1, 1
	local row = { first = 1 }

	local function problem(number, message)
		table.insert(gallery.problems, { line = number, text = message })
	end

	local function add_image(name, fields)
		table.insert(gallery.images, name)
		table.insert(gallery.fields, fields)
	end

	local function end_row()
		row.last = #gallery.images
		if row.last >= row.first then
			table.insert(gallery.rows, row)
		elseif row.height then
			gallery.height = row.height
			gallery.height_lines[line] = true
		end
		row = { first = #gallery.images + 1 }
	end

	local at = 1
	while at <= #text do
		local char = text:sub(at, at)
		if char == "\n" then
			end_row()
			at = at + 1
			line, line_start = line + 1, at
		elseif char:match("%s") then
			at = at + 1
		elseif char == "[" then
			local name, fields, after, problems = read_bracket(text, at)
			for _, found in ipairs(problems) do
				local _, above = text:sub(line_start, found.at - 1):gsub("\n", "")
				problem(line + above, found.text)
			end
			if name then
				add_image(name, fields)
			end
			local _, inside = text:sub(at, after - 1):gsub("\n", "")
			line = line + inside
			line_start = inside > 0 and after or line_start
			at = after
		else
			local token
			token, at = attributes.token(text, at)
			if token.unclosed then
				problem(line, "a quote is not closed")
			end
			local height = token.key == "cellh" and token.value:match("^%d+$")
			if height then
				row.height = math.max(1, tonumber(height))
			elseif token.key == "cellh" then
				problem(line, "cellh is not a number")
			elseif token.key and vim.list_contains(attributes.keys, token.key) then
				problem(line, ("%s belongs to an image, in brackets with its name"):format(token.key))
			elseif token.key then
				problem(line, ("a row has no attribute %s"):format(token.key))
			else
				add_image(token.value, {})
			end
		end
	end
	end_row()

	for _, laid in ipairs(gallery.rows) do
		laid.height = laid.height or gallery.height or M.ROW_HEIGHT
	end
	return gallery
end

-- The rows of a gallery file, or nil when the file cannot be read: { rows, images, fields, height,
-- problems }, where each row is { height, first, last } with first and last the indexes of its
-- images in images, the names of every image in order. Fields holds the attributes of each image by
-- key, height is the one a line holding only cellh=N sets, if any, and problems are what could not
-- be read, each { line, text }.
function M.read(path)
	local stat = vim.uv.fs_stat(path)
	if not stat then
		return nil
	end
	local stamp = ("%d.%d:%d"):format(stat.mtime.sec, stat.mtime.nsec, stat.size)
	local known = read_files[path]
	if known and known.stamp == stamp then
		return known.gallery
	end

	local gallery = parse(vim.fn.readfile(path))
	read_files[path] = { stamp = stamp, gallery = gallery }
	return gallery
end

-- Reports what could not be read in a gallery file.
function M.warn(path)
	local gallery = M.read(path)
	if not gallery or #gallery.problems == 0 then
		return
	end
	local messages = {}
	for _, problem in ipairs(gallery.problems) do
		table.insert(messages, ("%s:%d: %s"):format(vim.fs.basename(path), problem.line, problem.text))
	end
	vim.notify(table.concat(messages, "\n"), vim.log.levels.WARN)
end

-- Sets the height of the rows of a gallery file that set none of their own, as a line holding only
-- cellh=N at the top of the file. Without a height the line is taken out, and the rows are
-- ROW_HEIGHT high.
function M.set_height(path, height)
	local file_lines = vim.fn.readfile(path)
	local height_lines = parse(file_lines).height_lines
	local lines = {}
	for number, line in ipairs(file_lines) do
		if not height_lines[number] then
			table.insert(lines, line)
		end
	end
	if height then
		table.insert(lines, 1, "cellh=" .. height)
	end
	vim.fn.writefile(lines, path)
end

-- Lays a gallery out in the given columns of room. Aspects holds the width over the height of each
-- image, in cells. Returns { width, height, items }, the size of the block in cells and, for each
-- image, { row, col, width, height }, with row and col counted from zero from the block's top left
-- cell. The rows of images have an empty row between them, and each row stands in the middle of
-- the block, or at its left or right edge for a side of "left" or "right". With exact, the widths
-- and columns keep their fractions of a cell, for a page that draws in pixels; else they are whole
-- cells. Returns nil when an aspect is not known.
function M.layout(gallery, aspects, room, exact, side)
	local function whole(value)
		return exact and value or math.floor(value)
	end

	local laid = {}
	local width, top = 0, 0
	for _, row in ipairs(gallery.rows) do
		local gaps = (row.last - row.first) * M.GAP
		local total = 0
		for index = row.first, row.last do
			if not aspects[index] then
				return nil
			end
			total = total + aspects[index] * row.height
		end

		local height = row.height
		if total + gaps > room then
			height = math.max(1, math.floor(row.height * (room - gaps) / total))
		end
		local line = { top = top, height = height, items = {}, used = gaps }
		for index = row.first, row.last do
			local item_width = math.max(1, whole(aspects[index] * height))
			table.insert(line.items, { index = index, width = item_width })
			line.used = line.used + item_width
		end
		width = math.max(width, line.used)
		table.insert(laid, line)
		top = top + height + 1
	end

	local items = {}
	for _, line in ipairs(laid) do
		local spare = width - line.used
		local col = side == "left" and 0 or side == "right" and spare or whole(spare / 2)
		for _, item in ipairs(line.items) do
			items[item.index] = { row = line.top, col = col, width = item.width, height = line.height }
			col = col + item.width + M.GAP
		end
	end
	return { width = exact and width or math.ceil(width), height = math.max(1, top - 1), items = items }
end

return M
