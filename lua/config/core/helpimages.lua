-- Draws the images a help file links to, such as |shot.png width=600|, inline in place of the link.
-- The file is looked up in the assets directory beside the help file. The width and height are in
-- pixels and bound the image the way they bound the feh window, with the aspect ratio kept.
--
-- A link that stands alone on its line is drawn over the blank lines under it, so the cursor moves
-- through the image one line at a time, and an image narrower than the textwidth stands in the
-- middle of it. Where an image needs more blank lines than there are, they are added to the file,
-- with one more under it, and when its link is deleted the blank lines left under it go too.
--
-- Links that stand alone on lines next to each other form a gallery: rows of three images of one
-- height, each as wide as that height makes it, and a row too wide for the textwidth is made lower.
--
-- Only the images within a screen of the lines on view are drawn.

local M = {}

local formats = { png = true, jpg = true, jpeg = true, gif = true, webp = true, bmp = true, avif = true, heic = true, tiff = true, tif = true, svg = true, ico = true }

-- Every image leaves this many empty columns on each side of the textwidth.
local margin = 3
-- The height of a row of a gallery in lines, the columns between its images, and the images in a row.
local gallery_height = 10
local gallery_gap = 2
local gallery_columns = 3

local namespace = vim.api.nvim_create_namespace("help_images")
-- Each image alone on its line, or each gallery, has a mark from its first link to its last blank
-- line, which moves with the text. A mark is found again by the line it starts on.
local area_namespace = vim.api.nvim_create_namespace("help_image_areas")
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

			local name = inner:match("^(%S+)")
			local extension = name and name:match("%.(%w+)$")
			local path = extension and formats[extension:lower()] and vim.fs.joinpath(dir, "assets", name)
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
					broken = not readable(path, extension, stats[path]),
					width = tonumber(inner:match("width=(%d+)")),
					cell_width = tonumber(inner:match("cellw=(%d+)")),
					cell_height = tonumber(inner:match("cellh=(%d+)")),
					height = tonumber(inner:match("height=(%d+)")),
					align = require("config.core.helpbox").asked_side(inner),
				})
			end
		end
	end

	return found
end

-- Links alone on lines next to each other go together, and every other link stands on its own.
local function group_links(links)
	local groups = {}
	local at = 1
	while at <= #links do
		local group = { links[at] }
		while links[at].alone and links[at].blank == 0 and links[at + 1] and links[at + 1].alone and links[at + 1].row == links[at].row + 1 do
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
-- it cannot be read. A PNG carries its size in its header.
local sizes = {}

local function size_of(path)
	if sizes[path] == nil and path:lower():match("%.png$") then
		sizes[path] = Snacks.image.util.dim(path)
	elseif sizes[path] == nil then
		sizes[path] = "measuring"
		vim.system({ "magick", "identify", "-format", "%w %h", path .. "[0]" }, {}, function(result)
			local width, height = (result.stdout or ""):match("^(%d+) (%d+)")
			vim.schedule(function()
				sizes[path] = width and { width = tonumber(width), height = tonumber(height) } or false
			end)
		end)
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
local scale_queue = {}
local scale_jobs = 0
local max_scale_jobs = 3

local function start_scaling()
	while scale_jobs < max_scale_jobs and #scale_queue > 0 do
		local job = table.remove(scale_queue, 1)
		scale_jobs = scale_jobs + 1
		local partial = job.target .. ".part"
		-- The copy is marked 96 hashes per inch, so it is drawn at its pixel size times the
		-- terminal scale, which is never smaller than the cells it was scaled for.
		vim.system({ "magick", job.file .. "[0]", "-limit", "thread", "1", "-resize", job.size .. ">", "-units", "PixelsPerInch", "-density", "96", "png:" .. partial }, {}, function(result)
			if result.code == 0 then
				vim.uv.fs_rename(partial, job.target)
			else
				vim.uv.fs_unlink(partial)
			end
			vim.schedule(function()
				scaling[job.target] = nil
				scale_jobs = scale_jobs - 1
				start_scaling()
			end)
		end)
	end
end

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
	local name = ("%s-%dx%d.png"):format(vim.fn.sha256(path .. stat.mtime.sec .. stat.size):sub(1, 16), width, height)
	local target = vim.fs.joinpath(scaled_dir, name)
	if vim.uv.fs_stat(target) then
		return target
	end

	if not scaling[target] then
		scaling[target] = true
		vim.fn.mkdir(scaled_dir, "p")
		table.insert(scale_queue, { file = path, size = width .. "x" .. height, target = target })
		start_scaling()
	end
	return nil
end

-- The lines of hashes under a gallery: on each row from after to last, a hash in every cell an image
-- of the gallery covers, and spaces in the gaps.
local function gallery_hashes(options, after, last, textwidth)
	local lines = {}
	for row = after + 1, last do
		local cells = {}
		local width = 0
		for _, option in ipairs(options) do
			if row >= option.at[1] and row <= option.at[1] + option.max_height - 1 then
				for column = option.at[2], math.min(option.at[2] + option.max_width, textwidth) - 1 do
					cells[column] = true
					width = math.max(width, column + 1)
				end
			end
		end

		local line = {}
		for column = 0, width - 1 do
			table.insert(line, cells[column] and "#" or " ")
		end
		table.insert(lines, table.concat(line))
	end
	return lines
end

-- The lines under a gallery's last link that hold its hashes: lines of hashes, the empty lines between
-- its rows, and one blank line after. Before the first hashes, all the blank lines under it.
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

local function add_blank_lines(buf, after, count)
	if count <= 0 or not vim.bo[buf].modifiable or require("config.core.helpbox").after_undo(buf) then
		return
	end

	local blank = {}
	for _ = 1, count do
		table.insert(blank, "")
	end
	-- The lines join the undo step of the edit that made them needed.
	pcall(vim.cmd.undojoin)
	vim.api.nvim_buf_set_lines(buf, after, after, false, blank)
	render(buf)
end

-- Deletes the blank lines at the top of the area an image whose link is gone stood in. Where the
-- area still starts with text, such as a link that was edited rather than deleted, nothing goes.
local function remove_area(buf, id)
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end

	local mark = vim.api.nvim_buf_get_extmark_by_id(buf, area_namespace, id, { details = true })
	vim.api.nvim_buf_del_extmark(buf, area_namespace, id)
	if not mark[1] or not vim.bo[buf].modifiable or require("config.core.helpbox").after_undo(buf) then
		return
	end

	local lines = vim.api.nvim_buf_get_lines(buf, mark[1], mark[3].end_row + 1, false)
	local count = 0
	while lines[count + 1] and lines[count + 1]:match("^%s*$") do
		count = count + 1
	end
	if count == 0 then
		return
	end

	-- The lines go in the same undo step as the deleted link, so one undo brings both back.
	pcall(vim.cmd.undojoin)
	vim.api.nvim_buf_set_lines(buf, mark[1], mark[1] + count, false, {})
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

local function single_options(link, textwidth)
	local cell = Snacks.image.terminal.size()
	local limit = Snacks.image.config.doc
	local width = math.min(link.width and math.ceil(link.width / cell.cell_width) or limit.max_width, limit.max_width, textwidth - 2 * margin)
	local height = link.height and math.min(math.ceil(link.height / cell.cell_height), limit.max_height)

	return {
		pos = { link.row, link.first - 1 },
		range = link.blank > 0 and { link.row, link.first - 1, link.row + link.blank, 0 } or { link.row, link.first - 1, link.row, link.last },
		inline = true,
		conceal = link.alone,
		keep_lines = true,
		center_width = link.alone and textwidth or nil,
		max_width = width,
		max_height = height,
	}
end

-- Lays a gallery out in rows, and returns the options of each image and the lines the gallery
-- covers below its first line. It returns nothing while the size of any image is still unknown.
local function gallery_options(group, aspects, textwidth, top, limit)
	local options = {}
	local room = textwidth - 2 * margin
	local row = top
	for start = 1, #group, gallery_columns do
		local count = math.min(gallery_columns, #group - start + 1)
		local gaps = (count - 1) * gallery_gap
		local total = 0
		for at = start, start + count - 1 do
			if not aspects[at] then
				return nil, 0
			end
			total = total + aspects[at] * gallery_height
		end

		local height = gallery_height
		if total + gaps > room then
			height = math.max(1, math.floor(gallery_height * (room - gaps) / total))
		end

		local widths = {}
		local used = gaps
		for at = start, start + count - 1 do
			widths[at] = math.max(1, math.floor(aspects[at] * height))
			used = used + widths[at]
		end

		local column = margin + math.floor((room - used) / 2)
		for at = start, start + count - 1 do
			local link = group[at]
			options[at] = {
				pos = { link.row, link.first - 1 },
				range = { link.row, link.first - 1, link.row, link.last },
				inline = true,
				conceal = false,
				keep_lines = true,
				at = { row, column, limit },
				max_width = widths[at],
				max_height = height,
			}
			column = column + widths[at] + gallery_gap
		end
		row = row + height + 1
	end

	return options, row - 2 - top
end

local function on_update(buf)
	return function(placement)
		vim.schedule(function()
			if not placement.gallery and placement.link.alone then
				add_blank_lines(buf, placement.link.row + placement.link.blank, placement:state().loc.height - placement.link.blank)
			end
		end)
	end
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

-- Draws each image box: the image fits the block of hashes under its link, and the hashes and the link
-- are hidden. A block whose size does not match the image is resized, as a single image gets the
-- blank lines it needs. Returns whether an image size is still being read.
-- A change worked out on one pass is written later, when its rows are still the rows of the
-- buffer only if nothing changed the buffer in between, as another change worked out on the same
-- pass. A change that finds the buffer changed is left to the pass that the other change brings.
local function unchanged_since(buf, tick)
	return vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_changedtick(buf) == tick
end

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
		local ratio = vim.uv.fs_stat(path) and aspect(path)
		if ratio == nil then
			waiting = vim.uv.fs_stat(path) ~= nil or waiting
			goto next_box
		end

		-- A box takes the size and the side its link gives, as when a word in the link is edited.
		local width, height, side = fit(box, ratio, cell, textwidth)
		local rows = height + helpbox.spare_rows(side)
		if not resize and (width ~= box.width or rows ~= box.last - box.first + 1 or side ~= box.side) then
			resize = { box = box, width = width, height = rows, side = side }
		end
		local image_rows = math.max(1, box.last - box.first + 1 - helpbox.spare_rows(box.side))

		local column = box.column
		if box.side == "right" then
			column = math.max(0, textwidth - box.width)
		end
		vim.api.nvim_buf_set_extmark(buf, namespace, box.link - 1, box.link_first, { end_col = box.link_last, conceal = "" })
		-- The spaces over the hashes sit under every other mark, so the placeholder cells snacks writes
		-- for the image are drawn over them, and only the hashes the image leaves uncovered are hidden.
		for row = box.first, box.last do
			vim.api.nvim_buf_set_extmark(buf, namespace, row - 1, column, {
				virt_text = { { string.rep(" ", box.width) } },
				virt_text_pos = "overlay",
				priority = 1,
			})
		end

		local options = {
			pos = { box.link, box.link_first },
			range = { box.link, box.link_first, box.link, box.link_last },
			inline = true,
			conceal = false,
			keep_lines = true,
			at = { box.first, column, box.first + image_rows - 1 },
			max_width = box.width,
			max_height = image_rows,
		}
		-- A placement is found again by its image and how many boxes of that image come before it, so
		-- it stays the same placement when lines above it come and go.
		seen[path] = (seen[path] or 0) + 1
		local key = path .. "#box" .. seen[path]
		local placement = old[key]
		local source = scaled(path, options)
		if source then
			local same_image = placement and placement.source == source and placement.options.max_width == options.max_width and placement.options.max_height == options.max_height
			if placement and not same_image then
				close(buf, placement)
				placement = nil
			end
			if not placement then
				placement = Snacks.image.placement.new(buf, source, Snacks.config.merge({}, Snacks.image.config.doc, options))
				placement.source = source
			elseif not vim.deep_equal(placement.options, options) or not cells_in_place(buf, placement) then
				-- The image the terminal holds is placed again where its hashes are now.
				placement.opts = Snacks.config.merge({}, Snacks.image.config.doc, options)
				placement._state = nil
				placement:update()
			end
			placement.options = options
			placement.link = { row = box.link }
			-- A box keeps the lines it has, as an image of a gallery does.
			placement.gallery = true
			placement.box = true
			new[key] = placement
			old[key] = nil
		else
			waiting = true
			if placement then
				new[key] = placement
				old[key] = nil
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
	local current = {}
	local area_at = {}
	for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, area_namespace, 0, -1, {})) do
		area_at[mark[2]] = mark[1]
	end

	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)

	-- An image alone on its line takes a centred block of hashes in place of the blank lines under it,
	-- and is drawn as a box from then on. One image turns at a time, and the pass starts again.
	local convert = nil
	local hashes_for = nil

	for _, whole in ipairs(group_links(find_links(buf))) do
		local group = whole
		local first = whole[1]
		local last = whole[#whole]
		if #group == 1 and first.broken then
			goto next_group
		end

		if #group == 1 and first.alone then
			local ratio = aspect(first.path)
			if ratio == nil then
				waiting = true
			elseif not convert then
				local link = { pixel_width = first.width, pixel_height = first.height, cell_width = first.cell_width, cell_height = first.cell_height, align = first.align }
				local width, height, side = fit(link, ratio, cell, textwidth)
				local rows = height + require("config.core.helpbox").spare_rows(side)
				convert = { row = first.row, blank = first.blank, width = width, height = rows, side = side }
			end
			goto next_group
		end

		local keys = {}
		local aspects = {}
		for at, link in ipairs(group) do
			if link.broken then
				aspects[at] = missing_aspect
			else
				seen[link.path] = (seen[link.path] or 0) + 1
				keys[at] = link.path .. "#" .. seen[link.path]
				aspects[at] = aspect(link.path)
			end
		end

		local gallery = #whole > 1
		local options
		if gallery then
			local covered
			options, covered = gallery_options(group, aspects, textwidth, first.row, last.row + last.blank)
			if not options then
				waiting = true
			elseif not hashes_for then
				local wanted = gallery_hashes(options, last.row, first.row + covered, textwidth)
				table.insert(wanted, "")
				local under = vim.api.nvim_buf_get_lines(buf, last.row, last.row + last.blank, false)
				local count = gallery_area(under, last.blank)
				if not vim.deep_equal(vim.list_slice(under, 1, count), wanted) then
					hashes_for = { after = last.row, count = count, lines = wanted }
				end
				-- The spaces over the hashes sit under the cells snacks writes for the images, so only
				-- the hashes an image leaves uncovered, as under an image a row shorter, are hidden.
				for offset = 1, count do
					if under[offset]:find("#") then
						vim.api.nvim_buf_set_extmark(buf, namespace, last.row + offset - 1, 0, {
							virt_text = { { string.rep(" ", #under[offset]) } },
							virt_text_pos = "overlay",
							priority = 1,
						})
					end
				end
			end
		else
			options = { single_options(group[1], textwidth) }
		end

		if first.alone then
			local id = area_at[first.row - 1]
			id = vim.api.nvim_buf_set_extmark(buf, area_namespace, first.row - 1, 0, {
				id = id,
				end_row = last.row - 1 + last.blank,
				end_col = 0,
			})
			current[id] = true
		end

		local in_reach = last.row + last.blank >= first_row and first.row <= last_row
		-- An edit on the lines an image stands on, or on the line above or below them, can change
		-- how it is drawn. An image away from the edit has only moved with the text, and so have its
		-- marks.
		local touched = edit ~= nil and edit.first <= last.row + last.blank and edit.last > first.row - 2
		for at, link in ipairs(group) do
			if gallery then
				vim.api.nvim_buf_set_extmark(buf, namespace, link.row - 1, link.first - 1, { end_col = link.last, conceal = "" })
			end
			if link.broken then
				if options then
					draw_missing(buf, link, options[at])
				end
				goto next_link
			end

			local placement = old[keys[at]]
			local source = in_reach and options and scaled(link.path, options[at])
			-- An image out of reach keeps its placement while its size stays the same, so it is
			-- already drawn when it comes back into view.
			if not in_reach and options and placement and placement.options.max_width == options[at].max_width and placement.options.max_height == options[at].max_height then
				source = placement.source
			end
			if in_reach and options and not source then
				-- An image stays as it was drawn until the copy for its new size is ready.
				waiting = true
				if placement then
					new[keys[at]] = placement
					old[keys[at]] = nil
				end
			elseif source then
				-- The terminal keeps the image it scaled for a placement, so a new size takes a new
				-- placement.
				if placement and (placement.source ~= source or placement.options.max_width ~= options[at].max_width or placement.options.max_height ~= options[at].max_height) then
					close(buf, placement)
					placement = nil
				end
				local moved_with_text = unchanged
				if placement and not unchanged then
					local anchor = vim.api.nvim_buf_get_extmark_by_id(buf, anchor_namespace, placement.anchor, {})
					moved_with_text = anchor[1] == link.row - 1 and anchor[2] == link.first - 1 and same_shape(placement.options, options[at])
				end
				if not placement or touched or not moved_with_text then
					local opts = Snacks.config.merge({}, Snacks.image.config.doc, options[at], { on_update = on_update(buf) })
					if not placement then
						placement = Snacks.image.placement.new(buf, source, opts)
						placement.source = source
					else
						placement.opts = opts
						placement._state = nil
						placement:update()
					end
					placement.anchor = vim.api.nvim_buf_set_extmark(buf, anchor_namespace, link.row - 1, link.first - 1, { id = placement.anchor })
				else
					placement.opts.pos, placement.opts.range, placement.opts.at = options[at].pos, options[at].range, options[at].at
				end
				placement.link = link
				placement.options = options[at]
				placement.gallery = gallery
				new[keys[at]] = placement
				old[keys[at]] = nil
			end

			::next_link::
		end

		::next_group::
	end

	waiting = draw_boxes(buf, old, new, textwidth) or waiting

	local tick = vim.api.nvim_buf_get_changedtick(buf)
	if hashes_for then
		vim.schedule(function()
			if unchanged_since(buf, tick) then
				vim.api.nvim_buf_set_lines(buf, hashes_for.after, hashes_for.after + hashes_for.count, false, hashes_for.lines)
			end
		end)
	elseif convert then
		vim.schedule(function()
			if unchanged_since(buf, tick) then
				require("config.core.helpbox").convert(buf, convert.row, convert.blank, convert.width, convert.height, convert.side)
			end
		end)
	end

	for _, placement in pairs(old) do
		close(buf, placement)
	end

	placed[buf] = new

	for _, id in pairs(area_at) do
		if not current[id] then
			vim.schedule(function()
				remove_area(buf, id)
			end)
		end
	end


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
		return { row = range[1], first = range[2], last = range[4] - 1, gallery = placement.gallery and not placement.box or false, top = top }
	end
end

-- The link of an image of a buffer: { row, first, last, gallery, top }, with the row counted from
-- one and first and last the columns of its two bars, counted from zero. Top is the row, counted
-- from one, where the image starts. With a column, the link of the image drawn on that cell of
-- the row, the column counted from zero from the first column of the window's text. Without one,
-- the link on the row.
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
