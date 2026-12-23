-- Draws the images a help file links to, such as |shot.png width=600|, inline in place of the link.
-- The file is looked up in the assets directory beside the help file. The width and height are in
-- pixels and bound the image the way they bound the feh window, with the aspect ratio kept.
--
-- A link that stands alone on its line gets a block of hashes under it, a box, which helpbox
-- describes, and the image is drawn over the hashes. A link in a line of text is drawn where it is.
--
-- A link to a .gallery file alone on its line is a gallery, which helpgallery describes. It is
-- drawn over a block of hashes under its link, as an image in the middle is, with an image of the
-- gallery on each part of the block. Links to images alone on lines next to each other, the way a
-- gallery was written before galleries had files of their own, become a gallery file and a link
-- to it.
--
-- Only the images within a screen of the lines on view are drawn.

local attributes = require("config.core.helpattributes")

local M = {}

local formats = { png = true, jpg = true, jpeg = true, gif = true, webp = true, bmp = true, avif = true, heic = true, tiff = true, tif = true, svg = true, ico = true }

-- Every image leaves this many empty columns on each side of the textwidth.
local margin = 3
-- The images in a row of a gallery made from links on lines next to each other.
local converted_columns = 3

local namespace = vim.api.nvim_create_namespace("help_images")
-- Each placement has a mark on its link, which moves with the text the same way the image does.
local anchor_namespace = vim.api.nvim_create_namespace("help_image_anchors")

-- The placements drawn in each buffer, keyed by the image and how many times it was linked before.
local placed = {}

-- The rows changed in each buffer since its last pass, counted from zero, with the last row past
-- the end of the change.
local changed = {}
local attached = {}
-- The textwidth and cell size each buffer was last laid out for.
local laid_out_for = {}

local render

-- A PNG file is read without being converted, so one that does not start with the PNG signature,
-- such as a download that failed, is left as a link. In a gallery it is drawn as an empty box
-- that holds its place and carries its name. The answer for each file is kept until its time or
-- size on disk changes.
local png_checks = {}

local function readable(path, extension, stat)
	if extension:lower() ~= "png" then
		return true
	end

	local stamp = ("%d.%d:%d"):format(stat.mtime.sec, stat.mtime.nsec, stat.size)
	local check = png_checks[path]
	if check and check.stamp == stamp then
		return check.readable
	end

	local file = io.open(path, "rb")
	local header = file and file:read(8)
	if file then
		file:close()
	end
	png_checks[path] = { stamp = stamp, readable = header == "\137PNG\r\n\26\n" }
	return png_checks[path].readable
end

local function find_links(buf)
	local found = {}
	local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(buf))
	local lines, boxes = require("config.core.helpbox").snapshot(buf)
	local boxed = {}
	for _, box in ipairs(boxes) do
		boxed[box.link] = true
	end
	-- Each file is looked up once in a pass, however many links name it.
	local stats = {}
	for row, line in ipairs(lines) do
		local from = 1
		while not boxed[row] do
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
			if path and stats[path] == nil then
				stats[path] = vim.uv.fs_stat(path) or false
			end
			if path and stats[path] then
				local alone = (line:sub(1, first - 1) .. line:sub(last + 1)):match("^%s*$") ~= nil
				local blank = 0
				while alone and lines[row + blank + 1] and lines[row + blank + 1]:match("^[%s#]*$") do
					blank = blank + 1
				end
				table.insert(found, {
					row = row,
					blank = blank,
					alone = alone,
					first = first,
					last = last,
					path = path,
					gallery = gallery,
					broken = not gallery and not readable(path, extension, stats[path]),
					fields = parsed.fields,
					width = attributes.number(parsed.fields.width),
					cell_width = attributes.number(parsed.fields.cellw),
					cell_height = attributes.number(parsed.fields.cellh),
					height = attributes.number(parsed.fields.height),
					align = require("config.core.helpbox").asked_side(inner),
				})
			end
		end
	end

	return found
end

-- Links to images alone on lines next to each other go together, and every other link stands on
-- its own.
local function group_links(links)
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

-- The first and last rows worth drawing: a screen above and below what each window shows.
local function rows_in_reach(buf)
	local first, last = math.huge, -1
	for _, win in ipairs(vim.fn.win_findbuf(buf)) do
		local height = vim.api.nvim_win_get_height(win)
		first = math.min(first, vim.fn.line("w0", win) - height)
		last = math.max(last, vim.fn.line("w$", win) + height)
	end

	return first, last
end

-- The pixel size of each image: a table once known, "measuring" while magick reads it, false where
-- it cannot be read. Most formats carry their size in the header, and magick reads the others, such as
-- AVIF. It can fail when many images are read at once, so it is asked again before giving up.
local sizes = {}
local identify_tries = 3

local function identify(path, tries)
	vim.system({ "magick", "identify", "-format", "%w %h", path .. "[0]" }, {}, function(result)
		local width, height = (result.stdout or ""):match("^(%d+) (%d+)")
		vim.schedule(function()
			if not width and tries > 1 then
				vim.defer_fn(function()
					identify(path, tries - 1)
				end, 200)
				return
			end
			sizes[path] = width and { width = tonumber(width), height = tonumber(height) } or false
		end)
	end)
end

local function size_of(path)
	if sizes[path] == nil then
		local width, height = require("config.core.helpsize").read(path)
		if width and height and width > 0 and height > 0 then
			sizes[path] = { width = width, height = height }
		else
			sizes[path] = "measuring"
			identify(path, identify_tries)
		end
	end

	return sizes[path]
end

-- The width of an image over its height, counted in cells, once its size is known. The image is
-- not sent to the terminal for this.
local function aspect(path)
	local size = size_of(path)
	-- An image that cannot be read takes a square, so the gallery does not wait for it.
	if size == false then
		return 1
	end
	if size == "measuring" then
		return nil
	end

	local cell = Snacks.image.terminal.size()
	return (size.width / cell.cell_width) / (size.height / cell.cell_height)
end

-- An image larger than the cells it is drawn in is drawn from a copy of the original scaled down to
-- their pixels, so the terminal decodes and keeps no more pixels than it shows. The copies stay
-- between sessions.
local scaled_dir = vim.fs.joinpath(vim.fn.stdpath("cache"), "help-images")
local scaling = {}
local scale = require("config.core.magick").queue(3)

-- Returns the file to draw an image from in the cells the options allow, or nothing while it is
-- being measured or scaled.
local function scaled(path, options)
	local size = size_of(path)
	if size == "measuring" then
		return nil
	end

	local cell = Snacks.image.terminal.size()
	local width = options.max_width * cell.cell_width
	local height = (options.max_height or Snacks.image.config.doc.max_height) * cell.cell_height
	if size == false or (size.width <= width and size.height <= height) then
		return path
	end

	local stat = assert(vim.uv.fs_stat(path))
	local name = ("%s-%dx%d%s.png"):format(vim.fn.sha256(path .. stat.mtime.sec .. stat.size):sub(1, 16), width, height, path:lower():match("%.svg$") and "-clear" or "")
	local target = vim.fs.joinpath(scaled_dir, name)
	if vim.uv.fs_stat(target) then
		return target
	end

	if not scaling[target] then
		scaling[target] = true
		vim.fn.mkdir(scaled_dir, "p")
		-- The copy is marked 96 hashes per inch, so it is drawn at its pixel size times the terminal
		-- scale, which is never smaller than the cells it was scaled for.
		-- An SVG is drawn on a background, which is white unless it is told otherwise.
		local args = { "-background", "none", path .. "[0]", "-limit", "thread", "1", "-resize", width .. "x" .. height .. ">", "-units", "PixelsPerInch", "-density", "96" }
		scale(args, "png", target, function()
			scaling[target] = nil
		end)
	end
	return nil
end

-- The lines under the last link of a gallery written as links on lines next to each other that hold
-- its hashes: lines of hashes, the empty lines between its rows, and one blank line after. Before
-- the first hashes, all the blank lines under it.
local function gallery_area(lines, blank)
	if not (lines[1] and lines[1]:find("##")) then
		return blank
	end

	local count = 0
	while lines[count + 1] do
		local line = lines[count + 1]
		local hashes = line:find("##") ~= nil
		local gap = line == "" and lines[count + 2] and lines[count + 2]:find("##") ~= nil
		if not hashes and not gap then
			break
		end
		count = count + 1
	end
	if lines[count + 1] == "" then
		count = count + 1
	end
	return count
end

-- The width over the height, in cells, of the box that stands in for an image that cannot be read.
local missing_aspect = 2.4

-- Draws the outline of a box where the image of a broken link would stand, with its name inside.
local function draw_missing(buf, link, options)
	local width, height = options.max_width, options.max_height
	local top, column, limit = options.at[1], options.at[2], options.at[3]
	if width < 2 or height < 2 then
		return
	end

	local name = vim.fn.strcharpart(vim.fs.basename(link.path), 0, width - 4)
	local middle = math.floor((height - 1) / 2)
	for line = 0, height - 1 do
		local row = top - 1 + line
		if row > limit - 1 or row >= vim.api.nvim_buf_line_count(buf) then
			break
		end

		local text
		if line == 0 then
			text = "\u{250C}" .. string.rep("\u{2500}", width - 2) .. "\u{2510}"
		elseif line == height - 1 then
			text = "\u{2514}" .. string.rep("\u{2500}", width - 2) .. "\u{2518}"
		else
			local inside = line == middle and name or ""
			local left = math.floor((width - 2 - vim.fn.strchars(inside)) / 2)
			text = "\u{2502}" .. string.rep(" ", left) .. inside .. string.rep(" ", width - 2 - left - vim.fn.strchars(inside)) .. "\u{2502}"
		end
		vim.api.nvim_buf_set_extmark(buf, namespace, row, 0, {
			virt_text = { { text, "WinSeparator" } },
			virt_text_pos = "overlay",
			virt_text_win_col = column,
		})
	end
end

-- The options of an image whose link stands in a line of text, where snacks draws it.
local function single_options(link, textwidth)
	local cell = Snacks.image.terminal.size()
	local limit = Snacks.image.config.doc
	local width = math.min(link.width and math.ceil(link.width / cell.cell_width) or limit.max_width, limit.max_width, textwidth - 2 * margin)
	local height = link.height and math.min(math.ceil(link.height / cell.cell_height), limit.max_height)

	return {
		pos = { link.row, link.first - 1 },
		range = { link.row, link.first - 1, link.row, link.last },
		inline = true,
		conceal = false,
		keep_lines = true,
		max_width = width,
		max_height = height,
	}
end

-- Whether two sets of options draw an image the same way, wherever it stands.
local function same_shape(a, b)
	for key, value in pairs(a) do
		if key ~= "pos" and key ~= "range" and key ~= "at" and not vim.deep_equal(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end

	return (a.at and a.at[2]) == (b.at and b.at[2])
end

local function close(buf, placement)
	if placement.anchor then
		pcall(vim.api.nvim_buf_del_extmark, buf, anchor_namespace, placement.anchor)
	end
	placement:close()
end

-- Whether the cells of a placement drawn at a row still stand on the rows below it, one each. An
-- edit that writes a whole line moves the cells on it off their row.
local function cells_in_place(buf, placement)
	local snacks_namespace = vim.api.nvim_get_namespaces()["snacks.image"]
	local top = placement.opts.at and placement.opts.at[1] - 1
	for index, id in ipairs(placement.eids or {}) do
		local mark = vim.api.nvim_buf_get_extmark_by_id(buf, snacks_namespace, id, {})
		if not mark[1] or (top and mark[1] ~= top + index - 1) then
			return false
		end
	end
	return true
end

-- The width, height and side in cells of a single image of the given aspect. An image in the
-- middle without a size is as wide as a plain image was, and no image in the middle is higher
-- than one may be.
local function fit(link, ratio, cell, textwidth)
	local helpbox = require("config.core.helpbox")
	local limits = Snacks.image.config.doc
	local sizes = { width = cell.cell_width, height = cell.cell_height }
	local function size_on(side)
		local default_width = side == "centre" and math.min(limits.max_width, textwidth - 2 * margin) or nil
		local width, height = helpbox.size(vim.tbl_extend("force", link, { side = side }), ratio, sizes, textwidth, default_width)
		if side == "centre" and height > limits.max_height then
			height = limits.max_height
			width = math.max(2, math.floor(height * ratio + 0.5))
		end
		return width, height
	end

	local first_side = link.align or "centre"
	local width, height = size_on(first_side)
	local side = helpbox.side_for(link, width, textwidth)
	if side ~= first_side then
		width, height = size_on(side)
	end
	return width, height, side
end

-- A change worked out on one pass is written later, when its rows are still the rows of the
-- buffer only if nothing changed the buffer in between, as another change worked out on the same
-- pass. A change that finds the buffer changed is left to the pass that the other change brings.
local function unchanged_since(buf, tick)
	return vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_changedtick(buf) == tick
end

-- The layout of a gallery file in the room of a textwidth on a side, as helpgallery.layout gives
-- it, and the paths of its images. An image that is missing or cannot be read takes the place of an
-- empty box. Returns nothing while the size of an image is still being read, or for a gallery
-- without images.
local function gallery_layout(path, textwidth, side)
	local gallery = require("config.core.helpgallery").read(path)
	if not gallery or #gallery.images == 0 then
		return nil, nil, false
	end
	local dir = vim.fs.dirname(path)
	local aspects, paths, broken = {}, {}, {}
	for index, name in ipairs(gallery.images) do
		paths[index] = vim.fs.joinpath(dir, name)
		local extension = name:match("%.(%w+)$") or ""
		local stat = vim.uv.fs_stat(paths[index])
		broken[index] = not stat or not readable(paths[index], extension, stat)
		aspects[index] = broken[index] and missing_aspect or aspect(paths[index])
	end
	local helpgallery = require("config.core.helpgallery")
	local layout = helpgallery.layout(gallery, aspects, helpgallery.room(textwidth, side, margin), false, side)
	if not layout then
		return nil, nil, true
	end
	return layout, { paths = paths, broken = broken, names = gallery.images }, false
end

-- The width, height and side in cells the image or the gallery of a box takes, and for a gallery its
-- layout and files, as gallery_layout gives them. The last value is whether a size is still being
-- read. Without a width the box cannot be drawn yet, or at all.
local function box_size(box, dir, cell, textwidth)
	local path = vim.fs.joinpath(dir, "assets", box.name)
	if box.gallery then
		local side = box.align or "centre"
		local layout, files, measuring = gallery_layout(path, textwidth, side)
		if not layout then
			return nil, nil, nil, nil, nil, measuring
		end
		return layout.width, layout.height, side, layout, files, measuring
	end
	local exists = vim.uv.fs_stat(path) ~= nil
	local ratio = exists and aspect(path)
	if not ratio then
		return nil, nil, nil, nil, nil, exists and ratio == nil
	end
	-- A box takes the size and the side its link gives, as when a word in the link is edited.
	local width, height, side = fit(box, ratio, cell, textwidth)
	return width, height, side, nil, nil, false
end

-- The rows of a box its image or gallery fills, without the spare one under it.
function M.image_rows(buf, box)
	local rows = box.last - box.first + 1
	local textwidth = vim.bo[buf].textwidth > 0 and vim.bo[buf].textwidth or 78
	local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(buf))
	local _, height = box_size(box, dir, Snacks.image.terminal.size(), textwidth)
	return math.min(rows, height or rows)
end

-- Draws the image of a placement key with the given options over the hashes of a box, keeping the
-- placement of the last pass when it shows the same image at the same size. Returns whether the
-- image is still being measured or scaled.
local function place_in_box(buf, old, new, key, path, options, image)
	local placement = old[key]
	local source = scaled(path, options)
	if not source then
		if placement then
			new[key] = placement
			old[key] = nil
		end
		return true
	end
	local same_image = placement and placement.source == source and placement.options.max_width == options.max_width and placement.options.max_height == options.max_height
	if placement and not same_image then
		close(buf, placement)
		placement = nil
	end
	if not placement then
		placement = Snacks.image.placement.new(buf, source, Snacks.config.merge({}, Snacks.image.config.doc, options))
		placement.source = source
		require("config.core.helpanimation").play(placement.img, path)
	elseif not vim.deep_equal(placement.options, options) or not cells_in_place(buf, placement) then
		-- The image the terminal holds is placed again where its hashes are now.
		placement.opts = Snacks.config.merge({}, Snacks.image.config.doc, options)
		placement._state = nil
		placement:update()
	end
	placement.options = options
	placement.link = { row = options.range[1] }
	placement.image = image
	-- A box keeps the lines it has, and adds none under its link.
	placement.gallery = true
	placement.box = true
	new[key] = placement
	old[key] = nil
	return false
end

-- Draws each box: the image, or the images of a gallery, fit the block of hashes under the link,
-- and the hashes and the link are hidden. A block whose size does not match is resized, as a single
-- image gets the blank lines it needs. Returns whether a size is still being read.
local function draw_boxes(buf, old, new, textwidth)
	local helpbox = require("config.core.helpbox")
	local lines, boxes = helpbox.snapshot(buf)
	local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(buf))
	local cell = Snacks.image.terminal.size()
	local waiting = false
	local resize = nil
	local seen = {}

	for _, box in ipairs(boxes) do
		local path = vim.fs.joinpath(dir, "assets", box.name)
		local width, height, side, layout, files, measuring = box_size(box, dir, cell, textwidth)
		waiting = waiting or measuring
		if not width then
			goto next_box
		end
		-- The images to draw, each { path, row, col, width, height } in cells from the top left
		-- cell of the box.
		local images
		if layout then
			images = {}
			for index, item in pairs(layout.items) do
				images[index] = { path = files.paths[index], name = files.names[index], broken = files.broken[index], row = item.row, col = item.col, width = item.width, height = item.height }
			end
		else
			images = { { path = path, row = 0, col = 0, width = box.width, height = math.min(height, box.last - box.first + 1) } }
		end

		local rows = height + helpbox.spare_rows(lines, box, side, height)
		-- While text is typed, the box keeps its rows, and it takes or gives up the spare one when
		-- insert mode ends.
		local typing = vim.api.nvim_get_mode().mode:find("^[iR]") ~= nil
		if not resize and (width ~= box.width or (rows ~= box.last - box.first + 1 and not typing) or side ~= box.side) then
			resize = { box = box, width = width, height = rows, side = side }
		end

		local column = box.column
		if box.side == "right" then
			column = math.max(0, textwidth - box.width)
		end
		vim.api.nvim_buf_set_extmark(buf, namespace, box.link - 1, box.link_first, { end_col = box.link_last, conceal = "" })
		-- The spaces over the hashes sit under every other mark, so the placeholder cells snacks writes
		-- for the images are drawn over them, and only the hashes the images leave uncovered are hidden.
		for row = box.first, box.last do
			vim.api.nvim_buf_set_extmark(buf, namespace, row - 1, column, {
				virt_text = { { string.rep(" ", box.width) } },
				virt_text_pos = "overlay",
				priority = 1,
			})
		end

		-- A placement is found again by its box, how many boxes of that file come before it and its
		-- place in a gallery, so it stays the same placement when lines above it come and go.
		seen[path] = (seen[path] or 0) + 1
		for index, image in pairs(images) do
			local options = {
				pos = { box.link, box.link_first },
				range = { box.link, box.link_first, box.link, box.link_last },
				inline = true,
				conceal = false,
				keep_lines = true,
				at = { box.first + image.row, column + image.col, math.min(box.last, box.first + image.row + image.height - 1) },
				max_width = image.width,
				max_height = image.height,
			}
			if image.broken then
				draw_missing(buf, { path = image.path }, options)
			else
				local key = path .. "#box" .. seen[path] .. ":" .. index
				waiting = place_in_box(buf, old, new, key, image.path, options, image.name) or waiting
			end
		end

		::next_box::
	end

	if resize then
		local tick = vim.api.nvim_buf_get_changedtick(buf)
		vim.schedule(function()
			if not unchanged_since(buf, tick) then
				return
			end
			local box = resize.box
			helpbox.resize(buf, box, resize.width, resize.height, resize.side)
			-- A box that took its new size is drawn at once, as the window it changed in may not be
			-- the current one, where a change is drawn on the next TextChanged.
			local _, after = helpbox.snapshot(buf)
			for _, resized in ipairs(after) do
				local rows = resized.last - resized.first + 1
				if resized.link == box.link and resized.width == resize.width and rows == resize.height and resized.side == resize.side then
					render(buf)
				end
			end
		end)
	end
	return waiting
end

-- Writes the images of links on lines next to each other to a gallery file, and puts one link to it
-- in place of the links and the hashes under them. The images keep their link, alt and caption.
-- The file is named after the note, or after its directory for an index.txt, with a number. A file
-- of that name that lists the same images is used again, as when the links come back with an undo.
local function gather_gallery(buf, gather)
	local note = vim.api.nvim_buf_get_name(buf)
	local assets = vim.fs.joinpath(vim.fs.dirname(note), "assets")
	local base = vim.fn.fnamemodify(note, ":t:r")
	if base == "index" then
		base = vim.fs.basename(vim.fs.dirname(note))
	end

	local rows, row = {}, {}
	for _, link in ipairs(gather.links) do
		table.insert(row, attributes.entry(link.path:sub(#assets + 2), link.fields))
		if #row == converted_columns then
			table.insert(rows, table.concat(row, " "))
			row = {}
		end
	end
	if #row > 0 then
		table.insert(rows, table.concat(row, " "))
	end

	local name
	for number = 1, math.huge do
		name = ("%s-%d.gallery"):format(base, number)
		local file = vim.fs.joinpath(assets, name)
		if not vim.uv.fs_stat(file) then
			vim.fn.writefile(rows, file)
			break
		elseif vim.deep_equal(vim.fn.readfile(file), rows) then
			break
		end
	end
	vim.api.nvim_buf_set_lines(buf, gather.first - 1, gather.last, false, { "|" .. name .. "|", "" })
	-- The window of the note may not be the current one, where a change is drawn on the next
	-- TextChanged.
	render(buf)
end

-- A placement is kept from one pass to the next for as long as its image stays in the file, and is
-- only moved when its link moves, so editing the text around an image leaves it on screen.
function render(buf)
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end

	local edit = changed[buf]
	changed[buf] = nil
	local old = placed[buf] or {}
	local new = {}
	local seen = {}
	local textwidth = vim.bo[buf].textwidth > 0 and vim.bo[buf].textwidth or 78
	-- With no edit since the last pass and the same textwidth and cell size, every image is laid out
	-- the way it already is.
	local cell = Snacks.image.terminal.size()
	local layout = ("%d:%dx%d"):format(textwidth, cell.cell_width, cell.cell_height)
	local unchanged = edit == nil and laid_out_for[buf] == layout
	laid_out_for[buf] = layout
	local first_row, last_row = rows_in_reach(buf)
	local waiting = false

	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)

	-- An image or a gallery alone on its line takes a block of hashes in place of the blank lines
	-- under it, and is drawn as a box from then on. Links to images on lines next to each other become
	-- a gallery file and a link to it. One change is made at a time, and the pass starts again.
	local convert = nil
	local gather = nil
	local helpbox = require("config.core.helpbox")

	for _, group in ipairs(group_links(find_links(buf))) do
		local link = group[1]
		if #group > 1 then
			if not gather and vim.bo[buf].modifiable and not helpbox.after_undo(buf) then
				local last = group[#group]
				local under = vim.api.nvim_buf_get_lines(buf, last.row, last.row + last.blank, false)
				gather = { first = link.row, last = last.row + gallery_area(under, last.blank), links = group }
			end
			goto next_group
		end
		if link.broken or (link.gallery and not link.alone) then
			goto next_group
		end

		if link.alone then
			if not convert then
				if link.gallery then
					local side = link.align or "centre"
					local layout, _, measuring = gallery_layout(link.path, textwidth, side)
					waiting = waiting or measuring
					if layout then
						convert = { row = link.row, blank = link.blank, width = layout.width, height = layout.height, side = side }
					end
				else
					local ratio = aspect(link.path)
					if ratio == nil then
						waiting = true
					else
						local sizes = { pixel_width = link.width, pixel_height = link.height, cell_width = link.cell_width, cell_height = link.cell_height, align = link.align }
						local width, height, side = fit(sizes, ratio, cell, textwidth)
						convert = { row = link.row, blank = link.blank, width = width, height = height, side = side }
					end
				end
			end
			goto next_group
		end

		do
			-- An image in a line of text is drawn where its link is.
			seen[link.path] = (seen[link.path] or 0) + 1
			local key = link.path .. "#" .. seen[link.path]
			local options = single_options(link, textwidth)
			local in_reach = link.row >= first_row and link.row <= last_row
			-- An edit on the line of the link, or on the line above or below it, can change how the
			-- image is drawn. An image away from the edit has only moved with the text, and so have
			-- its marks.
			local touched = edit ~= nil and edit.first <= link.row and edit.last > link.row - 2
			local placement = old[key]
			local source = in_reach and scaled(link.path, options)
			-- An image out of reach keeps its placement while its size stays the same, so it is
			-- already drawn when it comes back into view.
			if not in_reach and placement and placement.options.max_width == options.max_width and placement.options.max_height == options.max_height then
				source = placement.source
			end
			if in_reach and not source then
				-- An image stays as it was drawn until the copy for its new size is ready.
				waiting = true
				if placement then
					new[key] = placement
					old[key] = nil
				end
			elseif source then
				-- The terminal keeps the image it scaled for a placement, so a new size takes a new
				-- placement.
				if placement and (placement.source ~= source or placement.options.max_width ~= options.max_width or placement.options.max_height ~= options.max_height) then
					close(buf, placement)
					placement = nil
				end
				local moved_with_text = unchanged
				if placement and not unchanged then
					local anchor = vim.api.nvim_buf_get_extmark_by_id(buf, anchor_namespace, placement.anchor, {})
					moved_with_text = anchor[1] == link.row - 1 and anchor[2] == link.first - 1 and same_shape(placement.options, options)
				end
				if not placement or touched or not moved_with_text then
					local opts = Snacks.config.merge({}, Snacks.image.config.doc, options)
					if not placement then
						placement = Snacks.image.placement.new(buf, source, opts)
						placement.source = source
						require("config.core.helpanimation").play(placement.img, link.path)
					else
						placement.opts = opts
						placement._state = nil
						placement:update()
					end
					placement.anchor = vim.api.nvim_buf_set_extmark(buf, anchor_namespace, link.row - 1, link.first - 1, { id = placement.anchor })
				else
					placement.opts.pos, placement.opts.range, placement.opts.at = options.pos, options.range, options.at
				end
				placement.link = link
				placement.options = options
				new[key] = placement
				old[key] = nil
			end
		end

		::next_group::
	end

	waiting = draw_boxes(buf, old, new, textwidth) or waiting

	local tick = vim.api.nvim_buf_get_changedtick(buf)
	if gather then
		vim.schedule(function()
			if unchanged_since(buf, tick) then
				gather_gallery(buf, gather)
			end
		end)
	elseif convert then
		vim.schedule(function()
			if unchanged_since(buf, tick) then
				helpbox.convert(buf, convert.row, convert.blank, convert.width, convert.height, convert.side)
			end
		end)
	end

	for _, placement in pairs(old) do
		close(buf, placement)
	end

	placed[buf] = new

	-- A gallery is laid out once the size of every image in it has been read.
	if waiting then
		vim.defer_fn(function()
			render(buf)
		end, 200)
	end
end

-- The placement whose image is drawn on a cell of a row. Snacks draws each row of an image as a
-- mark that starts at a fixed column of the window's text and holds one placeholder character for
-- each cell, in the highlight SnacksImage followed by the id of its placement.
local function placement_on_cell(buf, row, col)
	local snacks_namespace = vim.api.nvim_get_namespaces()["snacks.image"]
	if not snacks_namespace then
		return nil
	end
	for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, snacks_namespace, { row - 1, 0 }, { row - 1, -1 }, { details = true })) do
		local details = mark[4]
		local chunk = details.virt_text and details.virt_text[1]
		local id = chunk and type(chunk[2]) == "string" and chunk[2]:match("^SnacksImage(%d+)$")
		local start = details.virt_text_win_col
		if id and start and col >= start and col < start + vim.fn.strwidth(chunk[1]) then
			for _, placement in pairs(placed[buf] or {}) do
				if placement.id == tonumber(id) then
					return placement
				end
			end
		end
	end
end

local function link_of(placement)
	local options = placement.options
	local range = options and options.range
	if range and range[3] == range[1] then
		local top = options.at and options.at[1] or range[1]
		return { row = range[1], first = range[2], last = range[4] - 1, gallery = placement.image ~= nil, image = placement.image, top = top }
	end
end

-- The link of an image of a buffer: { row, first, last, gallery, image, top }, with the row counted
-- from one and first and last the columns of its two bars, counted from zero. For an image of a
-- gallery, gallery is true and image names the image, as the link names the gallery. Top is the
-- row, counted from one, where the image starts. With a column, the link of the image drawn on
-- that cell of the row, the column counted from zero from the first column of the window's text.
-- Without one, the link on the row.
function M.link_at(buf, row, col)
	if col then
		local placement = placement_on_cell(buf, row, col)
		return placement and link_of(placement)
	end
	for _, placement in pairs(placed[buf] or {}) do
		local link = link_of(placement)
		if link and link.row == row then
			return link
		end
	end
end

function M.setup()
	if not Snacks.image.supports_terminal() then
		return
	end

	local group = vim.api.nvim_create_augroup("help_images", { clear = true })
	local timer = assert(vim.uv.new_timer())

	vim.api.nvim_create_autocmd({ "BufWinEnter", "TextChanged", "InsertLeave", "WinScrolled" }, {
		group = group,
		callback = function(event)
			if vim.bo[event.buf].filetype == "help" then
				if not attached[event.buf] then
					attached[event.buf] = true
					vim.api.nvim_buf_attach(event.buf, false, {
						on_lines = function(_, buf, _, first, old_last, new_last)
							local edit = changed[buf]
							if edit then
								-- The rows of an earlier change below this one move with the lines
								-- it added or removed.
								local shift = new_last - old_last
								edit.first = edit.first >= old_last and edit.first + shift or edit.first
								edit.last = edit.last >= old_last and edit.last + shift or edit.last
								edit.first = math.min(edit.first, first)
								edit.last = math.max(edit.last, new_last)
							else
								changed[buf] = { first = first, last = new_last }
							end
						end,
						on_reload = function(_, buf)
							changed[buf] = { first = 0, last = math.huge }
						end,
						on_detach = function(_, buf)
							attached[buf] = nil
						end,
					})
				end
				timer:start(
					5,
					0,
					vim.schedule_wrap(function()
						render(event.buf)
					end)
				)
			end
		end,
	})

	vim.api.nvim_create_autocmd("OptionSet", {
		pattern = "textwidth",
		group = group,
		callback = function()
			local buf = vim.api.nvim_get_current_buf()
			if attached[buf] then
				timer:start(
					5,
					0,
					vim.schedule_wrap(function()
						render(buf)
					end)
				)
			end
		end,
	})

	-- A gallery file saved is drawn again in every note that links to it.
	vim.api.nvim_create_autocmd("BufWritePost", {
		pattern = "*.gallery",
		group = group,
		callback = function(event)
			require("config.core.helpgallery").warn(event.match)
			local link = "|" .. vim.fs.basename(event.match) .. "|"
			for buf in pairs(attached) do
				if vim.api.nvim_buf_is_valid(buf) and table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n"):find(link, 1, true) then
					render(buf)
				end
			end
		end,
	})

	vim.api.nvim_create_autocmd("BufWipeout", {
		group = group,
		callback = function(event)
			placed[event.buf] = nil
			changed[event.buf] = nil
			laid_out_for[event.buf] = nil
		end,
	})
end

return M
