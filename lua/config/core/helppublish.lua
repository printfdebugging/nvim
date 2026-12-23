-- Publishes a tree of help files as a website that looks and moves like Neovim showing them. The
-- tree holds index.txt at its root and a directory for each note under the heading it is listed
-- under, such as tooling/help-images/index.txt, with the note's images in an assets directory.
--
-- Each file is opened in a hidden window, so the page is drawn from what Neovim draws: the
-- treesitter captures and extmarks, the concealed text, and the colors of the colorscheme.

local attributes = require("config.core.helpattributes")

local M = {}

local formats = { png = true, jpg = true, jpeg = true, gif = true, webp = true, bmp = true, avif = true, svg = true, ico = true }

-- The same layout values as helpimages, so an image stands on the same cells as in the terminal.
local margin = 3
-- The images in a row of a gallery written as links on lines next to each other.
local link_gallery_columns = 3

-- The size of a cell in pixels: the terminal's, as snacks measures it for helpimages, so an image
-- covers the lines it covers there. help.js sets the line height to the same height over width.
local cell = { width = 9, height = 21 }

local function measure_cell(config)
	if config.cell then
		cell = config.cell
		return
	end

	-- Where snacks cannot ask the terminal, as on Windows, it answers with its default 9 by 18.
	local ok, size = pcall(function()
		return Snacks.image.terminal.size()
	end)
	local measured = ok and size and size.cell_width and not (size.cell_width == 9 and size.cell_height == 18)
	if measured then
		cell = { width = size.cell_width, height = size.cell_height }
	end
end

local function image_limits()
	local ok, doc = pcall(function()
		return Snacks.image.config.doc
	end)
	if ok and doc then
		return { width = doc.max_width or 80, height = doc.max_height or 40 }
	end

	return { width = 80, height = 40 }
end

local function read_file(path, size)
	local file = io.open(path, "rb")
	if not file then
		return nil
	end

	local data = file:read(size or "*a")
	file:close()
	return data
end

local function write_file(path, data)
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	local file = assert(io.open(path, "wb"))
	file:write(data)
	file:close()
end

local function u32(data, at)
	local a, b, c, d = data:byte(at, at + 3)
	return ((a * 256 + b) * 256 + c) * 256 + d
end

-- The number in count bytes of data from at, the lowest byte first.
local function le(data, at, count)
	local value = 0
	for index = at + count - 1, at, -1 do
		value = value * 256 + data:byte(index)
	end
	return value
end

-- The width and height of a WebP image, from the header of its lossy, lossless or extended format.
local function webp_size(data)
	local format = data:sub(13, 16)
	if format == "VP8 " and #data >= 30 then
		return le(data, 27, 2) % 16384, le(data, 29, 2) % 16384
	elseif format == "VP8L" and #data >= 25 then
		local bits = le(data, 22, 4)
		return bits % 16384 + 1, math.floor(bits / 16384) % 16384 + 1
	elseif format == "VP8X" and #data >= 30 then
		return le(data, 25, 3) + 1, le(data, 28, 3) + 1
	end
end

-- The width and height of an image whose header is not read here, such as AVIF, as ImageMagick
-- reads them, the way helpimages measures it in the terminal.
local function identify_size(path)
	if vim.fn.executable("magick") == 0 then
		return nil
	end

	local result = vim.system({ "magick", "identify", "-format", "%w %h", path .. "[0]" }):wait()
	local width, height = (result.stdout or ""):match("^(%d+) (%d+)")
	return tonumber(width), tonumber(height)
end

-- The width and height of an image in pixels, read from its header.
local function image_size(path)
	local data = read_file(path, 1024 * 1024)
	if not data or #data < 24 then
		return nil
	end

	if data:sub(1, 4) == "RIFF" and data:sub(9, 12) == "WEBP" then
		return webp_size(data)
	end

	if data:sub(1, 2) == "BM" and #data >= 26 then
		local height = le(data, 23, 4)
		return le(data, 19, 4), height >= 2 ^ 31 and 2 ^ 32 - height or height
	end

	if data:sub(1, 8) == "\137PNG\r\n\26\n" then
		return u32(data, 17), u32(data, 21)
	end

	if data:sub(1, 3) == "GIF" then
		local a, b, c, d = data:byte(7, 10)
		return a + b * 256, c + d * 256
	end

	if data:sub(1, 2) == "\255\216" then
		local at = 3
		while at + 8 <= #data and data:byte(at) == 255 do
			local marker = data:byte(at + 1)
			local length = data:byte(at + 2) * 256 + data:byte(at + 3)
			local frame = marker >= 0xC0 and marker <= 0xCF and marker ~= 0xC4 and marker ~= 0xC8 and marker ~= 0xCC
			if frame then
				return data:byte(at + 7) * 256 + data:byte(at + 8), data:byte(at + 5) * 256 + data:byte(at + 6)
			end
			at = at + 2 + length
		end
		return nil
	end

	local width = data:match('<svg[^>]-%swidth="([%d.]+)')
	local height = data:match('<svg[^>]-%sheight="([%d.]+)')
	if width and height then
		return tonumber(width), tonumber(height)
	end

	local box_width, box_height = data:match('viewBox="%s*[%d.%-]+[%s,]+[%d.%-]+[%s,]+([%d.]+)[%s,]+([%d.]+)')
	if box_width and box_height then
		return tonumber(box_width), tonumber(box_height)
	end

	return identify_size(path)
end

-- Whether a WebP or an AVIF image moves, from its header: a flag in an extended WebP, and the brand
-- avis in the file type box of an AVIF.
local function is_animated(path)
	local data = read_file(path, 1024)
	if not data or #data < 24 then
		return false
	end

	if data:sub(1, 4) == "RIFF" and data:sub(9, 12) == "WEBP" then
		return data:sub(13, 16) == "VP8X" and math.floor(data:byte(21) / 2) % 2 == 1
	end
	return data:sub(5, 8) == "ftyp" and data:sub(9, u32(data, 1)):find("avis", 1, true) ~= nil
end

-- The width of an image over its height, counted in cells. An image that cannot be read takes a
-- square, as in the terminal.
local function aspect(path)
	local width, height = image_size(path)
	if not width or not height or height == 0 then
		return 1
	end

	return (width / cell.width) / (height / cell.height)
end

local function html_escape(text)
	return (text:gsub("[&<>\"]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }))
end

local function url_escape(text)
	return (text:gsub("[^%w%-_.~/]", function(char)
		return ("%%%02X"):format(char:byte())
	end))
end

local function hex(color)
	return color and ("#%06x"):format(color) or nil
end

-- Opens a file in a hidden window as a help buffer, so its filetype plugins, treesitter and
-- autocommands run as they do in a real window.
local function open(path)
	local loaded = vim.fn.bufloaded(path) == 1
	local buf = vim.fn.bufadd(path)
	vim.fn.bufload(buf)
	local win = vim.api.nvim_open_win(buf, false, {
		relative = "editor",
		row = 0,
		col = 0,
		width = math.max(vim.o.columns - 2, 20),
		height = math.max(vim.o.lines - 4, 5),
		hide = true,
	})

	local view = {}
	vim.api.nvim_win_call(win, function()
		-- The help ftplugin of the config moves its window with wincmd, which a float refuses.
		pcall(vim.cmd, "setlocal filetype=help")
		-- A note written before images were marked with hashes is read with hashes in place of dots.
		require("config.core.helpbox").convert_dots(buf)
		pcall(vim.api.nvim_exec_autocmds, "BufWinEnter", { buffer = buf, modeline = false })
		view.conceal = vim.wo.conceallevel
		view.textwidth = vim.bo.textwidth > 0 and vim.bo.textwidth or 78
		view.tabstop = vim.bo.tabstop
	end)

	view.win = win
	view.close = function()
		vim.api.nvim_win_close(win, true)
		if not loaded then
			vim.api.nvim_buf_delete(buf, { force = true })
		end
	end
	view.buf = buf
	return view
end

local link_query = vim.treesitter.query.parse(
	"vimdoc",
	"(tag) @tag (taglink) @link (url) @url (codeblock) @code (h1 (heading) @h1) (h2 (heading) @h2) (h3 (heading) @h3) (column_heading (heading) @h4)"
)

-- The heading level each kind of vimdoc heading takes in the page. Level 1 is the page itself.
local heading_levels = { h1 = 2, h2 = 2, h4 = 2, h3 = 3 }

-- The tags, taglinks, urls, code blocks and headings of a buffer, from its vimdoc tree.
local function structure(buf)
	local found = { tags = {}, links = {}, code_rows = {}, headings = {} }
	local parser = vim.treesitter.get_parser(buf, "vimdoc")
	local tree = parser:parse(true)[1]
	for id, node in link_query:iter_captures(tree:root(), buf) do
		local kind = link_query.captures[id]
		local sr, sc, er, ec = node:range()
		local text = vim.treesitter.get_node_text(node, buf)
		if heading_levels[kind] then
			found.headings[sr] = heading_levels[kind]
		elseif kind == "tag" then
			table.insert(found.tags, { row = sr, col = sc, last = ec, name = text:sub(2, -2) })
		elseif kind == "link" then
			table.insert(found.links, { row = sr, col = sc, last = ec, name = text:sub(2, -2) })
		elseif kind == "url" then
			table.insert(found.links, { row = sr, col = sc, last = ec, name = text, url = true })
		else
			for row = sr, er - (ec == 0 and 1 or 0) do
				found.code_rows[row] = true
			end
		end
	end

	return found
end

-- The extmarks of a buffer, gathered while its window scrolls through it, so plugins that draw
-- only the lines on screen, such as the indent guides of indent-blankline, draw all of them.
local function window_marks(view)
	local buf, win = view.buf, view.win
	local count = vim.api.nvim_buf_line_count(buf)
	local height = vim.api.nvim_win_get_height(win)
	local has_ibl, ibl = pcall(require, "ibl")
	local seen, marks = {}, {}

	-- The page draws images itself, so the marks that draw them in the terminal stay out: the
	-- placeholder cells snacks writes for the kitty protocol, and the marks of helpimages.
	local image_namespaces = {}
	for name, id in pairs(vim.api.nvim_get_namespaces()) do
		if name:find("snacks") or name:find("image") then
			image_namespaces[id] = true
		end
	end
	for top = 1, count, height do
		vim.api.nvim_win_call(win, function()
			vim.fn.winrestview({ topline = top, lnum = top })
		end)
		if has_ibl then
			pcall(ibl.refresh, buf)
		end

		local last = math.min(count, top + height - 1)
		for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, { top - 1, 0 }, { last - 1, -1 }, { details = true })) do
			local details = mark[4]
			local key = table.concat({ details.ns_id, mark[2], mark[3], details.virt_text_win_col or "", details.virt_text_pos or "" }, ":")
			if not seen[key] and not image_namespaces[details.ns_id] then
				seen[key] = true
				table.insert(marks, mark)
			end
		end
	end

	return marks
end

-- Every highlight Neovim draws on the buffer, with its priority, and every concealed range.
local function highlights(buf, marks)
	local spans = {}
	local order = 0
	local function add(span)
		order = order + 1
		span.order = order
		table.insert(spans, span)
	end

	local parser = vim.treesitter.get_parser(buf, "vimdoc")
	parser:parse(true)
	parser:for_each_tree(function(tree, language_tree)
		local lang = language_tree:lang()
		local query = vim.treesitter.query.get(lang, "highlights")
		if not query then
			return
		end

		local depth = 0
		local parent = language_tree:parent()
		while parent do
			depth = depth + 1
			parent = parent:parent()
		end

		for id, node, metadata in query:iter_captures(tree:root(), buf) do
			local name = query.captures[id]
			local data = metadata[id] or {}
			local sr, sc, er, ec = node:range()
			local plain = name ~= "conceal" and name ~= "spell" and name ~= "nospell" and not name:match("^_")
			add({
				sr = sr,
				sc = sc,
				er = er,
				ec = ec,
				group = plain and ("@" .. name .. "." .. lang) or nil,
				priority = (tonumber(data.priority or metadata.priority) or 100) + depth,
				conceal = (data.conceal or metadata.conceal) ~= nil,
			})
		end
	end)

	local virtual = {}
	for _, mark in ipairs(marks) do
		local row, col, details = mark[2], mark[3], mark[4]
		local er, ec = details.end_row or row, details.end_col or col
		if details.hl_group or details.conceal then
			add({ sr = row, sc = col, er = er, ec = ec, group = details.hl_group, priority = details.priority or 4096, conceal = details.conceal ~= nil })
		end
		if details.virt_text then
			table.insert(virtual, { row = row, col = col, chunks = details.virt_text, pos = details.virt_text_pos, win_col = details.virt_text_win_col })
		end
	end

	return spans, virtual
end

-- The style of a highlight group, falling back from @markup.heading.4.vimdoc to @markup.heading.4
-- and on up, as Neovim does.
local function resolve(group)
	while group do
		local hl = vim.api.nvim_get_hl(0, { name = group, link = false })
		if next(hl) then
			return hl
		end
		group = group:match("^(.+)%.[^.]+$")
	end
end

local function style_css(hl)
	local fg, bg = hl.fg, hl.bg
	if hl.reverse then
		fg, bg = bg or "bg", fg or "fg"
	end

	local function color(value)
		if value == "fg" or value == "bg" then
			return "var(--" .. value .. ")"
		end
		return hex(value)
	end

	local rules = {}
	if fg then
		table.insert(rules, "color: " .. color(fg))
	end
	if bg then
		table.insert(rules, "background-color: " .. color(bg))
	end
	if hl.bold then
		table.insert(rules, "font-weight: bold")
	end
	if hl.italic then
		table.insert(rules, "font-style: italic")
	end
	if hl.underline then
		table.insert(rules, "text-decoration: underline")
	elseif hl.undercurl then
		table.insert(rules, "text-decoration: underline wavy")
	elseif hl.strikethrough then
		table.insert(rules, "text-decoration: line-through")
	end

	return #rules > 0 and table.concat(rules, "; ") or nil
end

-- Collects the classes of a site, one for each distinct style, and writes them as one stylesheet.
local function new_palette()
	local palette = { by_group = {}, by_css = {}, rules = {} }

	function palette.class(group)
		if not group then
			return nil
		end
		if palette.by_group[group] == nil then
			local hl = resolve(group)
			local css = hl and style_css(hl)
			if css and not palette.by_css[css] then
				palette.by_css[css] = "g" .. (#palette.rules + 1)
				table.insert(palette.rules, "." .. palette.by_css[css] .. " { " .. css .. " }")
			end
			palette.by_group[group] = css and palette.by_css[css] or false
		end

		return palette.by_group[group] or nil
	end

	function palette.stylesheet(config)
		local function get(name)
			return vim.api.nvim_get_hl(0, { name = name, link = false })
		end

		-- A transparent colorscheme leaves Normal without a background, and the terminal's shows.
		local normal = get("Normal")
		local fg = normal.fg or 0x839496
		local background = config.background and tonumber(config.background:gsub("^#", ""), 16)
		local bg = background or normal.bg or 0x002b36
		local function pair(name, fallback_fg, fallback_bg)
			local hl = get(name)
			local f, b = hl.fg, hl.bg
			if hl.reverse then
				f, b = b, f
			end
			return hex(f or fallback_fg), hex(b or fallback_bg)
		end

		local search_fg, search_bg = pair("Search", bg, 0xe0c060)
		local current_fg, current_bg = pair("CurSearch", search_fg and tonumber(search_fg:sub(2), 16), 0xe08040)
		-- The status line is drawn like the tabline: the file name as the selected tab on the fill.
		local status_fg, status_bg = pair("TabLine", fg, 0x2c2e33)
		local _, fill_bg = pair("TabLineFill", fg, bg)
		local selected_fg, selected_bg = pair("TabLineSel", fg, 0x2c2e33)
		local cursor_fg, cursor_bg = pair("Cursor", bg, fg)
		local lines = {
			":root {",
			"  --fg: " .. hex(fg) .. ";",
			"  --bg: " .. hex(bg) .. ";",
			"  --cursor-fg: " .. cursor_fg .. ";",
			"  --cursor-bg: " .. cursor_bg .. ";",
			"  --search-fg: " .. search_fg .. ";",
			"  --search-bg: " .. search_bg .. ";",
			"  --current-fg: " .. current_fg .. ";",
			"  --current-bg: " .. current_bg .. ";",
			"  --status-fg: " .. status_fg .. ";",
			"  --status-bg: " .. (fill_bg or status_bg) .. ";",
			"  --selected-fg: " .. selected_fg .. ";",
			"  --selected-bg: " .. selected_bg .. ";",
			"  --nontext: " .. (hex(get("NonText").fg) or hex(fg)) .. ";",
			"  --link: " .. (hex(get("@markup.link.vimdoc").fg or get("@markup.link").fg) or hex(fg)) .. ";",
			"  --error: " .. (hex(get("ErrorMsg").fg) or "#e06c75") .. ";",
			"  --cell-ratio: " .. (cell.height / cell.width) .. ";",
			"}",
		}

		return table.concat(vim.list_extend(lines, palette.rules), "\n") .. "\n"
	end

	return palette
end

-- The image links of a buffer, as helpimages finds them: a link whose first word names an image or
-- a .gallery file in the assets directory, and whether it stands alone on its line with blank
-- lines under it. Lines of hashes count as blank, as they are the lines a gallery covers.
local function find_images(lines, dir, code_rows)
	local found = {}
	for index, line in ipairs(lines) do
		local row = index - 1
		local from = 1
		while not code_rows[row] do
			local first, last, inner = line:find("|([^|]+)|", from)
			if not first then
				break
			end
			from = last + 1

			local parsed = attributes.parse(inner)
			local name = parsed.name
			local extension = name and name:match("%.(%w+)$")
			local gallery = extension ~= nil and extension:lower() == "gallery"
			local path = extension and (formats[extension:lower()] or gallery) and vim.fs.joinpath(dir, "assets", name)
			if path and vim.uv.fs_stat(path) then
				local alone = (line:sub(1, first - 1) .. line:sub(last + 1)):match("^%s*$") ~= nil
				local blank = 0
				while alone and lines[index + blank + 1] and lines[index + blank + 1]:match("^[%s#]*$") do
					blank = blank + 1
				end
				table.insert(found, {
					row = row,
					blank = blank,
					alone = alone,
					first = first - 1,
					last = last,
					name = name,
					path = path,
					gallery = gallery,
					fields = parsed.fields,
					width = attributes.number(parsed.fields.width),
					height = attributes.number(parsed.fields.height),
				})
			end
		end
	end

	return found
end

local function group_images(links)
	local groups = {}
	local at = 1
	while at <= #links do
		local group = { links[at] }
		local function joins(link, next_link)
			return not link.gallery and not next_link.gallery and link.alone and link.blank == 0 and next_link.alone and next_link.row == link.row + 1
		end
		while links[at + 1] and joins(links[at], links[at + 1]) do
			at = at + 1
			table.insert(group, links[at])
		end
		table.insert(groups, group)
		at = at + 1
	end

	return groups
end

-- The address a click on an image opens, if its link attribute gives one.
local function image_href(link)
	local href = link.fields.link
	return href ~= "" and href or nil
end

-- The images of a gallery, laid out by helpgallery in fractions of a cell on a side, as placements
-- from the given row and column of its top left cell. A gallery on the right ends at the textwidth,
-- as its hashes do. Without a column the gallery stands in the middle of the room, which starts at
-- the margin.
local function gallery_placements(placements, gallery, dir, row, col, textwidth, side)
	local aspects, links = {}, {}
	for index, name in ipairs(gallery.images) do
		links[index] = { name = name, path = vim.fs.joinpath(dir, name), fields = gallery.fields[index] }
		aspects[index] = aspect(links[index].path)
	end
	local helpgallery = require("config.core.helpgallery")
	local room = helpgallery.room(textwidth, side, margin)
	local layout = helpgallery.layout(gallery, aspects, room, true, side)
	if side == "right" then
		col = textwidth - layout.width
	else
		col = col or margin + (room - layout.width) / 2
	end
	for index, item in pairs(layout.items) do
		table.insert(placements, { link = links[index], row = row + item.row, col = col + item.col, width = item.width, height = item.height })
	end
	return layout
end

-- Lays out the images in cells, as helpimages does. An image or a gallery with a block of hashes
-- under its link stands on its hashes. A gallery written as links on lines next to each other
-- starts on its first link and covers the lines under its last link, hashes or blank, and any
-- other image covers the blank lines under its link. Returns where each
-- image stands, the blank lines to add or, with a negative count, to drop, so an image that is not
-- in a block keeps one spare line under it, the rows whose hashes a gallery covers, and the blocks
-- of hashes, each { row, rows, col, width, side }.
local function layout_images(groups, lines, textwidth)
	local placements = {}
	local inserts = {}
	local covered_rows = {}
	local blocks = {}
	local limits = image_limits()
	local room = textwidth - 2 * margin
	local helpbox = require("config.core.helpbox")
	local boxes = {}
	for _, box in ipairs(helpbox.find(lines, textwidth)) do
		boxes[box.link - 1] = box
	end

	for _, group in ipairs(groups) do
		local first, last = group[1], group[#group]
		local box = #group == 1 and first.alone and boxes[first.row]
		local gallery = box and box.gallery and require("config.core.helpgallery").read(first.path)
		if box then
			-- Hashes on the right stand at the margin, where helpimages draws the image.
			local col = box.side == "right" and math.max(0, textwidth - box.width) or box.column
			table.insert(blocks, { row = box.first - 1, rows = box.last - box.first + 1, col = col, width = box.width, side = box.side })
		end
		if gallery then
			gallery_placements(placements, gallery, vim.fs.dirname(first.path), box.first - 1, box.column, textwidth, box.side)
			for covered_row = box.first - 1, box.last - 1 do
				covered_rows[covered_row] = true
			end
		elseif box then
			-- The image fills the rows of the box but a spare one under it.
			local block = blocks[#blocks]
			table.insert(placements, { link = first, row = block.row, col = block.col, width = box.width, height = helpbox.image_rows(box, aspect(first.path)) })
		elseif #group == 1 and first.alone then
			local a = aspect(first.path)
			local max_width = math.min(first.width and math.ceil(first.width / cell.width) or limits.width, limits.width, room)
			local max_height = first.height and math.min(math.ceil(first.height / cell.height), limits.height) or limits.height
			local width, height = max_width, max_width / a
			if height > max_height then
				height = max_height
				width = height * a
			end
			-- The image stands on whole lines, and its width follows from them in fractions of a
			-- cell, so it fills its lines. The terminal rounds the width to cells instead.
			height = math.max(1, math.floor(height + 0.5))
			width = math.min(height * a, max_width)

			table.insert(placements, { link = first, row = first.row, col = (textwidth - width) / 2, width = width, height = height })
			if first.blank ~= height then
				table.insert(inserts, { after = math.min(first.row + first.blank, first.row + height), count = height - first.blank })
			end
		elseif #group > 1 then
			local gallery = { rows = {}, images = {}, fields = {} }
			for at, link in ipairs(group) do
				gallery.images[at] = link.name
				gallery.fields[at] = link.fields
				if (at - 1) % link_gallery_columns == 0 then
					table.insert(gallery.rows, { height = require("config.core.helpgallery").ROW_HEIGHT, first = at })
				end
				gallery.rows[#gallery.rows].last = at
			end
			local layout = gallery_placements(placements, gallery, vim.fs.dirname(first.path), first.row, nil, textwidth, "centre")

			for covered_row = first.row, last.row + last.blank do
				covered_rows[covered_row] = true
			end

			local covered = layout.height - 1
			local area = last.row - first.row + last.blank
			if covered + 1 > area then
				table.insert(inserts, { after = last.row + last.blank, count = covered + 1 - area })
			elseif covered + 1 < area then
				local extra = math.min(area - covered - 1, last.blank)
				table.insert(inserts, { after = last.row + last.blank - extra, count = -extra })
			end
		end
	end

	return placements, inserts, covered_rows, blocks
end

local function display_width(char)
	return char:byte() < 128 and 1 or vim.fn.strdisplaywidth(char)
end

-- Builds the cells of one line as Neovim draws it: each holds a character, its highlight group,
-- the link it belongs to and the tag that starts on it.
local function line_cells(line, marks, view)
	local cells = {}
	local at = 1
	local hiding = false
	-- A tag starts on its star, which is concealed, so its anchor goes on the next cell drawn.
	local anchor = nil
	while at <= #line do
		local char = line:match("^[%z\1-\127\194-\244][\128-\191]*", at)
		local byte = at - 1
		local mark = marks[byte] or {}
		anchor = mark.anchor or anchor
		if mark.conceal and view.conceal >= 2 then
			hiding = true
		elseif mark.conceal and view.conceal == 1 then
			if not hiding then
				table.insert(cells, { char = " " })
			end
			hiding = true
		else
			hiding = false
			mark.cell = #cells
			if char == "\t" then
				local count = view.tabstop - (#cells % view.tabstop)
				for _ = 1, count do
					table.insert(cells, { char = " ", group = mark.group, link = mark.link })
				end
			else
				table.insert(cells, { char = char, group = mark.group, link = mark.link, anchor = anchor })
				anchor = nil
				for _ = 2, display_width(char) do
					table.insert(cells, { char = "", group = mark.group, link = mark.link })
				end
			end
		end
		mark.cell = mark.cell or #cells
		marks[byte] = mark
		at = at + #char
	end

	return cells
end

local function chunk_cells(chunks, link)
	local cells = {}
	for _, chunk in ipairs(chunks) do
		local group = type(chunk[2]) == "table" and chunk[2][#chunk[2]] or chunk[2]
		for char in chunk[1]:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
			table.insert(cells, { char = char, group = group, link = link })
		end
	end

	return cells
end

-- The attributes of a link to an address. A link off the site opens in a new tab, so the site stays
-- open.
local function href_html(href)
	local target = href:match("^https?://") and ' target="_blank" rel="noopener"' or ""
	return 'href="' .. html_escape(href) .. '"' .. target
end

local function cells_html(cells, palette)
	local out = {}
	local open_link = nil
	local run_class, run_text = nil, {}

	local function flush()
		if #run_text > 0 then
			local text = html_escape(table.concat(run_text))
			table.insert(out, run_class and ('<span class="' .. run_class .. '">' .. text .. "</span>") or text)
		end
		run_text = {}
	end

	-- The space in front of a hidden ~, or where hashes stood, would let the cursor go past the text
	-- and scroll the page sideways, so a line ends at its last cell that draws something.
	local last = #cells
	while last > 0 do
		local c = cells[last]
		if c.char ~= " " or c.link or c.anchor or palette.class(c.group) then
			break
		end
		last = last - 1
	end

	for index = 1, last do
		local c = cells[index]
		local class = palette.class(c.group)
		if c.link ~= open_link or class ~= run_class or c.anchor then
			flush()
			if c.link ~= open_link then
				if open_link then
					table.insert(out, "</a>")
				end
				if c.link then
					table.insert(out, "<a " .. href_html(c.link) .. ">")
				end
				open_link = c.link
			end
			if c.anchor then
				table.insert(out, '<span class="tag" id="' .. html_escape(c.anchor) .. '"></span>')
			end
			run_class = class
		end
		-- A vertical bar is drawn as a guide the whole height of the line, so guides join up. It holds
		-- a space, the character it covers, so copied code keeps its indent and no bars.
		if c.char == "\u{2502}" then
			flush()
			table.insert(out, '<span class="guide ' .. (class or "") .. '"> </span>')
		else
			table.insert(run_text, c.char)
		end
	end
	flush()
	if open_link then
		table.insert(out, "</a>")
	end

	local heading = cells.level and (' role="heading" aria-level="%d"'):format(cells.level) or ""
	return '<div class="l"' .. heading .. ">" .. table.concat(out) .. "</div>"
end

local page_template = [[
<!DOCTYPE html>
<html lang="en" style="--tw: %d">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="darkreader-lock">
<title>%s</title>
%s
<link rel="stylesheet" href="%shelp.css">
<link rel="stylesheet" href="%scolors.css">
</head>
<body>
<main id="view">
<div id="buffer" data-root="%s" data-name="%s">
%s
</div>
</main>
<div id="bars"><div id="statusline"><span id="file"></span><span id="right">%s</span></div><div id="cmdline"><span id="message"></span><span id="count"></span></div></div>
<script src="%stags.js"></script>
<script src="%shelp.js"></script>
</body>
</html>
]]

-- The first paragraph of prose in a note, without its marks, as a description of at most 160
-- characters. Prose starts at the left edge or a paragraph indent, after the contents.
local function first_paragraph(lines, found)
	local words = {}
	for index, line in ipairs(lines) do
		local row = index - 1
		local prose = not found.code_rows[row] and not found.headings[row] and line:match("^%s?%s?%s?%a") and not line:find("%.%.%.%.") and not line:find("|%S+|%s*$")
		if #words > 0 and line:match("^%s*$") then
			break
		end
		if prose and row > 0 then
			table.insert(words, vim.trim(line))
		elseif #words > 0 then
			break
		end
	end

	local text = table.concat(words, " "):gsub("|([^|%s]+)[^|]*|", "%1"):gsub("%*(%S+)%*", "%1"):gsub("%s+", " ")
	if #text > 160 then
		text = text:sub(1, 157):gsub("%s+%S*$", "") .. "..."
	end
	return text
end

-- The tags in the head of a page: description, canonical address and the Open Graph card.
local function head_html(config, note, title, description, up)
	local tags = {}
	local function add(format, ...)
		local values = vim.tbl_map(html_escape, { ... })
		table.insert(tags, format:format(unpack(values)))
	end

	if config.icon then
		add('<link rel="icon" href="%s">', up .. "assets/" .. url_escape(config.icon))
	end
	if config.url then
		add('<link rel="alternate" type="application/atom+xml" title="%s" href="%s">', config.name or config.url, up .. "feed.xml")
	end
	if description ~= "" then
		add('<meta name="description" content="%s">', description)
	end
	if config.url then
		local base = config.url:gsub("/$", "")
		local address = base .. "/" .. (note.rel == "" and "" or url_escape(note.rel) .. "/")
		add('<link rel="canonical" href="%s">', address)
		add('<meta property="og:url" content="%s">', address)
		if config.image then
			add('<meta property="og:image" content="%s">', base .. "/assets/" .. url_escape(config.image))
		end
	end
	add('<meta property="og:title" content="%s">', title)
	add('<meta property="og:type" content="%s">', note.rel == "" and "website" or "article")
	if config.name then
		add('<meta property="og:site_name" content="%s">', config.name)
	end
	if description ~= "" then
		add('<meta property="og:description" content="%s">', description)
	end
	add('<meta name="twitter:card" content="%s">', "summary")

	return table.concat(tags, "\n")
end

local function page_href(from, to, anchor)
	local up = from == "" and "" or string.rep("../", #vim.split(from, "/"))
	if to == from and anchor then
		return "#" .. url_escape(anchor)
	end

	local path = up .. (to == "" and "" or to .. "/") .. "index.html"
	return anchor and (path .. "#" .. url_escape(anchor)) or path
end

-- The home link and the links config.show names, for the right of the status line.
local function links_html(config, up)
	-- The house is nf-cod-home and the feed nf-oct-rss, from the Nerd Font the site draws its text in.
	local home = ('<a href="%sindex.html" title="home"><span class="home">&#xEB06;</span></a>'):format(up)
	if config.url then
		home = home .. ('<a href="%sfeed.xml" title="feed"><span class="home">&#xF428;</span></a>'):format(up)
	end
	local items = {}
	for _, name in ipairs(config.show or {}) do
		local link = (config.links or {})[name]
		if link then
			local outside = link.url:match("^%a[%w+.-]*:") ~= nil
			local url = outside and link.url or (up .. link.url)
			local target = link.url:match("^https?://") and ' target="_blank" rel="noopener"' or ""
			local inside = link.icon and ('<img src="%sassets/%s" alt="%s">'):format(up, html_escape(link.icon), name) or name
			table.insert(items, ('<a href="%s" title="%s"%s>%s</a>'):format(html_escape(url), name, target, inside))
		end
	end

	local separator = #items > 0 and '<span class="sep"> | </span>' or ""
	return '<span id="links">' .. home .. separator .. table.concat(items) .. "</span>"
end

-- The widest a cell gets on the page, in CSS pixels: help.css sets the font size to at most
-- 15px, and a character of a monospace font is 0.6 of it wide. A small copy of an image has two
-- pixels for each CSS pixel of its cells at that size, as a screen with a scale of 2 shows them.
local page_cell_width = 15 * 0.6
local small_copy_scale = 2

-- Formats whose small copy would lose what they are: an SVG draws at any size, and a GIF may move.
local keep_whole = { svg = true, gif = true, ico = true }

local small_copies_writing = {}
local write_small_copy = nil

-- The page draws an image from a WebP copy scaled down to the pixels of its cells, in the folder
-- small under the note's assets, and opens the image file itself in its viewer. Returns the copy's
-- path under assets and the image's size, or nothing when the image is drawn from its own file: an
-- image that is already that small, one that moves or is in a format in keep_whole, or any image
-- without magick.
-- A copy newer than its image is kept from the last publish, and the others are written in the
-- background, counted in progress.
local function small_copy(placement, dir, progress)
	local link = placement.link
	local extension = (link.name:match("%.(%w+)$") or ""):lower()
	if keep_whole[extension] or vim.fn.executable("magick") == 0 then
		return nil
	end

	local width, height = image_size(link.path)
	local pixels = page_cell_width * small_copy_scale
	local box_width = math.ceil(placement.width * pixels)
	local box_height = math.ceil(placement.height * pixels * cell.height / cell.width)
	if not width or not height or (width <= box_width and height <= box_height) or is_animated(link.path) then
		return nil
	end

	local name = ("small/%s-%dx%d.webp"):format(link.name, box_width, box_height)
	local target = vim.fs.joinpath(dir, name)
	local copy = vim.uv.fs_stat(target)
	if (not copy or copy.mtime.sec < vim.uv.fs_stat(link.path).mtime.sec) and not small_copies_writing[target] then
		small_copies_writing[target] = true
		progress.started = progress.started + 1
		write_small_copy = write_small_copy or require("config.core.magick").queue(vim.uv.available_parallelism())
		vim.fn.mkdir(vim.fs.dirname(target), "p")
		-- The copy is turned upright as the image's orientation tag says, as the browser shows the
		-- image, and has its tags taken out.
		local args = { link.path .. "[0]", "-limit", "thread", "1", "-auto-orient", "-resize", box_width .. "x" .. box_height .. ">", "-strip", "-quality", "82" }
		write_small_copy(args, "webp", target, function(written)
			small_copies_writing[target] = nil
			progress.done(written, link.name)
		end)
	end
	return name, width, height
end

-- Deletes the small copies in a note's assets that its page no longer draws. A copy still being
-- written has a name of its own until it is complete, and stays.
local function remove_small_copies(dir, kept)
	local small = vim.fs.joinpath(dir, "small")
	if vim.fn.isdirectory(small) == 0 then
		return
	end
	for name, kind in vim.fs.dir(small) do
		if kind == "file" and not kept["small/" .. name] and not name:match("%.part$") then
			vim.uv.fs_unlink(vim.fs.joinpath(small, name))
		end
	end
end

local function render(note, tags, palette, out, config, progress)
	local view = note.view
	local buf = view.buf
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local spans, virtual = highlights(buf, window_marks(view))
	local found = note.structure

	-- The marks of each line, one per byte: the winning highlight, conceal, link and tag.
	local marks, priority, order = {}, {}, {}
	for row = 0, #lines - 1 do
		marks[row], priority[row], order[row] = {}, {}, {}
	end

	local function mark(row, byte)
		marks[row][byte] = marks[row][byte] or {}
		return marks[row][byte]
	end

	for _, span in ipairs(spans) do
		for row = span.sr, math.min(span.er, #lines - 1) do
			local first = row == span.sr and span.sc or 0
			local last = row == span.er and span.ec or #lines[row + 1]
			for byte = first, last - 1 do
				local m = mark(row, byte)
				if span.conceal then
					m.conceal = true
				end
				local p, o = priority[row][byte], order[row][byte]
				if span.group and (not p or span.priority > p or (span.priority == p and span.order > o)) then
					m.group = span.group
					priority[row][byte], order[row][byte] = span.priority, span.order
				end
			end
		end
	end

	local function link_range(row, first, last, href)
		for byte = first, last - 1 do
			mark(row, byte).link = href
		end
	end

	local function resolve_link(name)
		if name:match("^https?://") then
			return name
		end
		local target = tags[name]
		return target and page_href(note.rel, target.page, target.anchor) or nil
	end

	for _, link in ipairs(found.links) do
		local href = link.url and link.name or resolve_link(link.name)
		if href then
			link_range(link.row, link.col, link.last, href)
		end
	end

	-- A link with fields, such as |guide line=12|, is no taglink to the vimdoc parser.
	for index, line in ipairs(lines) do
		local row = index - 1
		for first, name, last in line:gmatch("()|([^|%s]+)%s+[%w_]+=[^|]*|()") do
			local href = not found.code_rows[row] and resolve_link(name)
			if href then
				link_range(row, first - 1, last - 1, href)
			end
		end
	end

	for _, tag in ipairs(found.tags) do
		mark(tag.row, tag.col).anchor = tag.name
	end

	local dir = vim.fs.dirname(note.path)
	local images = find_images(lines, dir, found.code_rows)
	local placements, inserts, covered_rows, blocks = layout_images(group_images(images), lines, view.textwidth)
	for row in pairs(note.drop_rows or {}) do
		table.insert(inserts, { after = row - 1, count = -1 })
	end
	local alone_link = {}
	for _, link in ipairs(images) do
		if link.alone then
			alone_link[link] = true
			for byte = link.first, link.last - 1 do
				mark(link.row, byte).conceal = true
			end
		else
			link_range(link.row, link.first, link.last, image_href(link) or "assets/" .. url_escape(link.name))
		end
		-- A gallery is copied as its images.
		local gallery = link.gallery and require("config.core.helpgallery").read(link.path)
		if gallery then
			require("config.core.helpgallery").warn(link.path)
		end
		for _, name in ipairs(gallery and gallery.images or { link.name }) do
			local target = vim.fs.joinpath(out, note.rel, "assets", name)
			vim.fn.mkdir(vim.fs.dirname(target), "p")
			vim.uv.fs_copyfile(vim.fs.joinpath(vim.fs.dirname(link.path), name), target)
		end
	end

	-- An image hides the link it is drawn for at any conceal level.
	local image_rows = {}
	for link in pairs(alone_link) do
		image_rows[link.row] = true
	end

	local rows = {}
	for row = 0, #lines - 1 do
		local line_view = image_rows[row] and vim.tbl_extend("force", view, { conceal = 2 }) or view
		rows[row + 1] = line_cells(lines[row + 1], marks[row], line_view)
		rows[row + 1].level = found.headings[row]
	end
	if found.tags[1] and found.tags[1].row == 0 then
		rows[1].level = 1
	end

	-- An image or a gallery covers its hashes, and the text beside them stays. Hashes on the right are
	-- the last stretch of hashes on their line, wherever concealed text before them puts it, and other
	-- hashes are the ones in the columns of the block. A line of hashes alone under a gallery is empty.
	for row in pairs(covered_rows) do
		if lines[row + 1]:match("^[%s#]*$") then
			rows[row + 1] = {}
		end
	end
	for _, block in ipairs(blocks) do
		for row = block.row + 1, block.row + block.rows do
			local cells = rows[row] or {}
			local from, to = block.col + 1, block.col + block.width
			if block.side == "right" then
				to = #cells
				while to > 0 and cells[to].char ~= "#" do
					to = to - 1
				end
				from = to
				while from > 1 and cells[from - 1].char == "#" do
					from = from - 1
				end
			end
			for at = math.max(from, 1), math.min(to, #cells) do
				if cells[at].char == "#" then
					cells[at].char = " "
				end
			end
		end
	end

	for _, v in ipairs(virtual) do
		local cells = rows[v.row + 1]
		local m = marks[v.row][v.col]
		local start = v.win_col or (m and m.cell) or #cells
		local added = chunk_cells(v.chunks, nil)
		if v.pos == "inline" then
			for i, c in ipairs(added) do
				table.insert(cells, start + i, c)
			end
		elseif v.pos == "overlay" or v.win_col then
			for i, c in ipairs(added) do
				while #cells < start + i do
					table.insert(cells, { char = " " })
				end
				c.link = cells[start + i].link
				cells[start + i] = c
			end
		elseif v.pos == "eol" then
			table.insert(cells, { char = " " })
			vim.list_extend(cells, added)
		end
	end

	-- Blank lines go in and out from the bottom up, so the rows above each change keep their numbers.
	table.sort(inserts, function(a, b)
		return a.after > b.after
	end)
	for _, insert in ipairs(inserts) do
		for _ = 1, insert.count do
			table.insert(rows, insert.after + 2, {})
		end
		for _ = 1, -insert.count do
			table.remove(rows, insert.after + 2)
		end
		for _, placement in ipairs(placements) do
			if placement.row > insert.after then
				placement.row = placement.row + insert.count
			end
		end
	end

	local html = {}
	for _, cells in ipairs(rows) do
		table.insert(html, cells_html(cells, palette))
	end

	-- An image loads as the window comes near it, and is decoded without holding up the page.
	local assets_dir = vim.fs.joinpath(out, note.rel, "assets")
	local kept = {}
	for _, p in ipairs(placements) do
		local style = ("top: calc(%d * var(--lh)); left: %.3fch; width: %.3fch; height: calc(%d * var(--lh))"):format(p.row, p.col, p.width, p.height)
		local file = "assets/" .. url_escape(p.link.name)
		local small, width, height = small_copy(p, assets_dir, progress)
		local source = ('src="%s"'):format(html_escape(file))
		if small then
			kept[small] = true
			local src = "assets/" .. url_escape(small)
			-- A small copy that cannot be loaded gives way to the image file. The handler is on the
			-- tag, so it is there however early the copy fails.
			local fallback = "this.onerror = null; this.src = this.dataset.full"
			source = ('src="%s" data-full="%s" data-size="%dx%d" onerror="%s"'):format(html_escape(src), html_escape(file), width, height, fallback)
		end
		-- An image with a link is a link to it, with its caption as a tooltip. Any other image opens in
		-- the viewer, with its caption under it.
		local alt, caption = html_escape(p.link.fields.alt or p.link.name), p.link.fields.caption
		local href = image_href(p.link)
		if href then
			local title = caption and (' title="%s"'):format(html_escape(caption)) or ""
			local image = '<a class="image-link" %s%s style="%s"><img %s alt="%s" loading="lazy" decoding="async"></a>'
			table.insert(html, image:format(href_html(href), title, style, source, alt))
		else
			local data = caption and (' data-caption="%s"'):format(html_escape(caption)) or ""
			local image = '<img class="image" %s%s alt="%s" loading="lazy" decoding="async" style="%s">'
			table.insert(html, image:format(source, data, alt, style))
		end
	end
	remove_small_copies(assets_dir, kept)

	local up = note.rel == "" and "" or string.rep("../", #vim.split(note.rel, "/"))
	local name = note.rel == "" and "index.txt" or (note.rel .. "/index.txt")
	local tag = note.title or (note.rel == "" and "index" or vim.fs.basename(note.rel))
	local title = tag
	if config.name then
		title = note.rel == "" and config.name or (tag .. " - " .. config.name)
	end
	local description = first_paragraph(lines, found)
	local head = head_html(config, note, title, description, up)
	if config.url then
		local address = config.url:gsub("/$", "") .. "/" .. (note.rel == "" and "" or url_escape(note.rel) .. "/")
		local changed = os.date("!%Y-%m-%dT%H:%M:%SZ", vim.uv.fs_stat(note.path).mtime.sec)
		note.feed = { rel = note.rel, title = tag, url = address, lines = lines, headings = found.headings, description = description, changed = changed }
	end
	local links = links_html(config, up)
	local page = page_template:format(view.textwidth, html_escape(title), head, up, up, up, html_escape(name), table.concat(html, "\n"), links, up, up)
	write_file(vim.fs.joinpath(out, note.rel, "index.html"), page)
end

-- The folder of the nearest config.lua at or above path whose type is "publish", and its table.
function M.find_config(path)
	local found = vim.fs.find("config.lua", { upward = true, path = path, limit = math.huge, type = "file" })
	for _, file in ipairs(found) do
		local ok, config = pcall(dofile, file)
		if ok and type(config) == "table" and config.type == "publish" then
			return vim.fs.dirname(file), config
		end
	end
end

local function copy_tree(from, to)
	for name, kind in vim.fs.dir(from, { depth = math.huge }) do
		local target = vim.fs.joinpath(to, name)
		if kind == "directory" then
			vim.fn.mkdir(target, "p")
		else
			vim.fn.mkdir(vim.fs.dirname(target), "p")
			vim.uv.fs_copyfile(vim.fs.joinpath(from, name), target)
		end
	end
end

-- A note stays out of the site when one of its last lines carries "visibility=private", as in the
-- modeline "vim: set ft=help: visibility=private".
local PRIVATE_MARKER_LINES = 3

local function is_private(buf)
	local count = vim.api.nvim_buf_line_count(buf)
	local from = math.max(0, count - PRIVATE_MARKER_LINES)
	for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, from, count, false)) do
		if line:match("visibility%s*=%s*private") then
			return true
		end
	end
	return false
end

-- Reads the lines of a note's file as a note is read: { lines, headings, private }, with dots that
-- marked an image's cells as hashes, the headings by row as structure finds them, and whether the
-- note is private.
local function read_lines(lines)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	require("config.core.helpbox").convert_dots(buf)
	local note = { lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false), headings = structure(buf).headings, private = is_private(buf) }
	vim.api.nvim_buf_delete(buf, { force = true })
	return note
end

-- The names and places of the links in a note, taglinks and links with fields alike.
local function note_links(note)
	local links = {}
	for _, link in ipairs(note.structure.links) do
		if not link.url then
			table.insert(links, { name = link.name, row = link.row, col = link.col })
		end
	end

	local lines = vim.api.nvim_buf_get_lines(note.view.buf, 0, -1, false)
	for index, line in ipairs(lines) do
		if not note.structure.code_rows[index - 1] then
			for first, name in line:gmatch("()|([^|%s]+)%s+[%w_]+=[^|]*|") do
				table.insert(links, { name = name, row = index - 1, col = first - 1 })
			end
		end
	end

	return links
end

-- Publishes the site of the config.lua above root, or root itself when there is none. Without a
-- root, the config is looked for above the current file and then above the working directory.
-- A link from a public note to a private one stops the publish, unless options.force is set.
function M.publish(root, out, options)
	options = options or {}
	local config
	if root then
		local config_root
		config_root, config = M.find_config(root)
		root = config_root or root
	else
		root, config = M.find_config(vim.fn.expand("%:p:h"))
		if not root then
			root, config = M.find_config(vim.uv.cwd())
		end
		root = root or vim.uv.cwd()
	end
	config = config or {}
	measure_cell(config)

	root = vim.fs.normalize(vim.fn.fnamemodify(root, ":p")):gsub("/$", "")
	out = vim.fs.normalize(vim.fn.fnamemodify(out or vim.fs.joinpath(root, "build"), ":p")):gsub("/$", "")
	local out_name = vim.fs.relpath(root, out)
	if out_name == "." then
		vim.notify("Publish: the output folder is the notes folder, and private notes would be deleted", vim.log.levels.ERROR)
		return 0
	end

	local notes = {}
	for name, kind in vim.fs.dir(root, {
		depth = 3,
		skip = function(dir)
			return dir ~= out_name and not dir:match("^%.") and not dir:match("^assets$") and not dir:match("/assets$")
		end,
	}) do
		local depth = #vim.split(name, "/")
		if kind == "file" and vim.fs.basename(name) == "index.txt" and (depth == 1 or depth == 3) then
			local rel = vim.fs.dirname(name)
			table.insert(notes, { path = vim.fs.joinpath(root, name), rel = rel == "." and "" or rel })
		end
	end
	table.sort(notes, function(a, b)
		return a.rel < b.rel
	end)

	-- A tag on the first line names the page itself, and a link to it opens the page at its top.
	-- A private note's tags go into private_tags and never reach the site.
	local tags = {}
	local private_tags = {}
	local public = {}
	for _, note in ipairs(notes) do
		note.view = open(note.path)
		note.structure = structure(note.view.buf)
		local private = note.rel ~= "" and is_private(note.view.buf)
		local into = private and private_tags or tags
		for _, tag in ipairs(note.structure.tags) do
			if into[tag.name] then
				vim.notify(("Publish: tag %s is in %s and %s"):format(tag.name, into[tag.name].page, note.rel), vim.log.levels.WARN)
			else
				into[tag.name] = { page = note.rel, anchor = tag.row > 0 and tag.name or nil }
				note.title = note.title or (tag.row == 0 and tag.name or nil)
			end
		end
		local base = note.rel ~= "" and vim.fs.basename(note.rel)
		if base and not into[base] then
			into[base] = { page = note.rel }
		end

		if private then
			note.view.close()
			vim.fn.delete(vim.fs.joinpath(out, note.rel), "rf")
		else
			table.insert(public, note)
		end
	end

	-- The index drops the lines that list a private note. Any other link to one is a mistake to fix.
	local problems = {}
	for _, note in ipairs(public) do
		note.drop_rows = {}
		for _, link in ipairs(note_links(note)) do
			if private_tags[link.name] and not tags[link.name] then
				if note.rel == "" then
					note.drop_rows[link.row] = true
				else
					local text = ("links to %s, a private note in %s"):format(link.name, private_tags[link.name].page)
					table.insert(problems, { filename = note.path, lnum = link.row + 1, col = link.col + 1, text = text })
				end
			end
		end
	end

	if #problems > 0 and not options.force then
		for _, note in ipairs(public) do
			note.view.close()
		end
		vim.fn.setqflist({}, " ", { title = "Publish: links to private notes", items = problems })
		local message = "Publish: %d links to private notes, in the quickfix list. Remove them, or run :Publish! to publish them as plain text."
		vim.notify(message:format(#problems), vim.log.levels.ERROR)
		return 0
	end

	-- Small copies of images are written in the background, and a message says when the last one
	-- is done. Their callbacks run after this function returns.
	local progress = { started = 0, finished = 0, failed = {} }
	function progress.done(written, name)
		progress.finished = progress.finished + 1
		if not written then
			table.insert(progress.failed, name)
		end
		if progress.finished < progress.started then
			return
		end
		if #progress.failed == 0 then
			vim.notify(("Publish: %d small copies of images written"):format(progress.started))
		else
			local message = "Publish: %d small copies of images written, %d failed and their pages show the image files: %s"
			vim.notify(message:format(progress.started - #progress.failed, #progress.failed, table.concat(progress.failed, ", ")), vim.log.levels.WARN)
		end
	end

	local palette = new_palette()
	for _, note in ipairs(public) do
		render(note, tags, palette, out, config, progress)
		note.view.close()
	end

	-- The tags go in order, so the file changes only when a tag does.
	local site_tags = {}
	local names = vim.tbl_keys(tags)
	table.sort(names)
	for _, name in ipairs(names) do
		local target = tags[name]
		table.insert(site_tags, vim.json.encode(name) .. ":" .. vim.json.encode(page_href("", target.page, target.anchor)))
	end
	write_file(vim.fs.joinpath(out, "tags.js"), "window.helpTags = {" .. table.concat(site_tags, ",") .. "};\n")

	if config.url then
		local feed_notes = {}
		for _, note in ipairs(public) do
			table.insert(feed_notes, note.feed)
		end
		require("config.core.helpfeed").update(root, out, config, feed_notes, read_lines)
	end

	-- Search engines find every public page from the sitemap, with the day its note last changed.
	if config.url then
		local base = config.url:gsub("/$", "")
		local entries = { '<?xml version="1.0" encoding="UTF-8"?>', '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' }
		for _, note in ipairs(public) do
			local address = base .. "/" .. (note.rel == "" and "" or url_escape(note.rel) .. "/")
			table.insert(entries, ("  <url><loc>%s</loc><lastmod>%s</lastmod></url>"):format(html_escape(address), note.feed.changed:sub(1, 10)))
		end
		table.insert(entries, "</urlset>")
		write_file(vim.fs.joinpath(out, "sitemap.xml"), table.concat(entries, "\n") .. "\n")
		write_file(vim.fs.joinpath(out, "robots.txt"), ("User-agent: *\nAllow: /\nSitemap: %s/sitemap.xml\n"):format(base))
	end

	local stylesheet = palette.stylesheet(config)
	-- config.font names one file, or a table of files by face: regular, bold, italic, bold_italic.
	if config.font then
		local faces = type(config.font) == "table" and config.font or { regular = config.font }
		local styles = {
			regular = { "normal", "normal" },
			bold = { "bold", "normal" },
			italic = { "normal", "italic" },
			bold_italic = { "bold", "italic" },
		}
		local face = '@font-face { font-family: "site"; src: url("assets/%s"); font-weight: %s; font-style: %s; font-display: swap; }\n'
		for _, name in ipairs({ "regular", "bold", "italic", "bold_italic" }) do
			local style = styles[name]
			if faces[name] then
				stylesheet = stylesheet .. face:format(faces[name], style[1], style[2])
			end
		end
		stylesheet = stylesheet .. 'body { font-family: "site", monospace; }\n'
	end
	if config.background_image then
		stylesheet = stylesheet .. (':root { --page-image: url("assets/%s"); }\n'):format(config.background_image)
	end
	write_file(vim.fs.joinpath(out, "colors.css"), stylesheet)

	local assets = vim.fs.joinpath(root, "assets")
	if vim.fn.isdirectory(assets) == 1 then
		copy_tree(assets, vim.fs.joinpath(out, "assets"))
	end

	local web = vim.fs.joinpath(vim.fn.stdpath("config"), "publish")
	for _, file in ipairs({ "help.css", "help.js" }) do
		vim.uv.fs_copyfile(vim.fs.joinpath(web, file), vim.fs.joinpath(out, file))
	end

	local skipped = #notes - #public
	local message = ("Publish: %d pages written to %s, %d private notes left out"):format(#public, out, skipped)
	if progress.started > 0 then
		message = message .. (", writing %d small copies of images in the background"):format(progress.started)
	end
	vim.notify(message)
	return #public
end

return M
