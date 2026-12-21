-- A gallery of a help file: a file in the assets directory whose name ends in .gallery, linked
-- from the help file like an image, as |castles.gallery|. Each line of the file is a row of the
-- gallery, and names its images, in the same directory, with spaces between them:
--
--    cellh=8
--    castle1.png cave.png ashrama.png
--    court.png cat.png cellh=12
--
-- The images of a row are of one height, each as wide as that height makes it. A row is as high as
-- a word cellh=N on its line says. A row without one is as high as a line holding only cellh=N
-- says, anywhere in the file, or 10 cells. A row too wide for the room is made lower. Empty lines
-- are skipped. The gallery is drawn over a block of hashes under its link, as a single image in
-- the middle is. A word left or right in the link, as |castles.gallery left|, stands the whole
-- gallery on that side with text beside it, as it does for an image.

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

-- The rows of a gallery file, or nil when the file cannot be read: { rows, images, height }, where
-- each row is { height, first, last } with first and last the indexes of its images in images, the
-- names of every image in order, and height is the one a line holding only cellh=N sets, if any.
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

	local gallery = { rows = {}, images = {} }
	local row_height = M.ROW_HEIGHT
	for _, line in ipairs(vim.fn.readfile(path)) do
		local row = { first = #gallery.images + 1 }
		for word in line:gmatch("%S+") do
			local height = word:match("^cellh=(%d+)$")
			if height then
				row.height = math.max(1, tonumber(height))
			else
				table.insert(gallery.images, word)
			end
		end
		row.last = #gallery.images
		if row.last >= row.first then
			table.insert(gallery.rows, row)
		elseif row.height then
			row_height = row.height
			gallery.height = row.height
		end
	end
	for _, row in ipairs(gallery.rows) do
		row.height = row.height or row_height
	end
	read_files[path] = { stamp = stamp, gallery = gallery }
	return gallery
end

-- Sets the height of the rows of a gallery file that set none of their own, as a line holding only
-- cellh=N at the top of the file. Without a height the line is taken out, and the rows are
-- ROW_HEIGHT high.
function M.set_height(path, height)
	local lines = {}
	for _, line in ipairs(vim.fn.readfile(path)) do
		if not line:match("^%s*cellh=%d+%s*$") then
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
