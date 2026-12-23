-- An image box in a help file: an image link alone on its line, and under it a block of hashes that
-- marks where the image stands. Hashes at the start of the lines put the image on the left and the
-- text on its right, hashes that end at the margin the other way round, and hashes with only spaces
-- around them stand the image in the middle, with no text beside it:
--
--    |court.png cellw=26|
--    ##########################   A court is 13.4 by 6.1 metres, which is
--    ##########################   close to the shape of a terminal window.
--
-- helpimages sizes the block to the image and draws the image over it. This module keeps the text
-- beside the block wrapped while it is typed, and on a reflow.

local M = {}

local attributes = require("config.core.helpattributes")

-- The files a box is drawn for: images, and galleries, which helpgallery describes.
local formats = { png = true, jpg = true, jpeg = true, gif = true, webp = true, bmp = true, avif = true, svg = true, gallery = true }

-- Records a box's size and side, below with the other box records.
local remember

-- The spaces between the hashes and the text beside them.
M.GAP = "   "

local function width_of(text)
	return text:find("[\128-\255]") and vim.api.nvim_strwidth(text) or #text
end

local function textwidth_of(textwidth)
	if textwidth and textwidth > 0 then
		return textwidth
	end
	return vim.bo.textwidth > 0 and vim.bo.textwidth or 78
end

-- Writes new lines over the lines from first to last, counted from one, and changes only the end of
-- each line that differs. The start of a line that stays the same keeps its extmarks, as the cells
-- an image is drawn with, which a new whole line would move off its row.
local function write_lines(buf, first, last, new_lines)
	local old = vim.api.nvim_buf_get_lines(buf, first - 1, last, false)
	local common = math.min(#old, #new_lines)
	for index = 1, common do
		local before, after = old[index], new_lines[index]
		if before ~= after then
			local same = 0
			while same < #before and same < #after and before:byte(same + 1) == after:byte(same + 1) do
				same = same + 1
			end
			-- The change starts on the first byte of a character.
			while same > 0 and (before:byte(same + 1) or 0) >= 0x80 and (before:byte(same + 1) or 0) < 0xC0 do
				same = same - 1
			end
			local row = first + index - 2
			vim.api.nvim_buf_set_text(buf, row, same, row, #before, { after:sub(same + 1) })
		end
	end
	if #new_lines > common then
		vim.api.nvim_buf_set_lines(buf, first - 1 + common, first - 1 + common, false, vim.list_slice(new_lines, common + 1))
	elseif #old > common then
		vim.api.nvim_buf_set_lines(buf, first - 1 + common, last, false, {})
	end
end

-- The side, the number of hashes and the column they start at of a line of a box, or nil for any
-- other line. Hashes after spaces alone are on the right when they end at the margin, and in the
-- middle otherwise.
local function hashes_of(line, textwidth)
	local left = line:match("^(##+)")
	if left and not line:sub(#left + 1, #left + 1):match("#") then
		return "left", #left, 0
	end
	local before, right = line:match("^(.-)(##+)%s*$")
	if not right then
		return nil
	end
	if before:match("%S") or #before + #right == textwidth then
		return "right", #right, #before
	end
	return "centre", #right, #before
end

-- Whether a line holds hashes and spaces alone.
local function hashes_only(line)
	return line ~= nil and line:find("##") ~= nil and line:match("^[%s#]+$") ~= nil
end

-- The text of a line of a box, without its hashes and the gap beside them.
function M.text_of(box, line)
	if box.side == "centre" then
		return ""
	elseif box.side == "left" then
		-- The text starts after the gap, so a hash right after the hashes of the box is one of them.
		return vim.trim((line:sub(box.width + 1):gsub("^#+", "")))
	end
	local last = line:find("##+%s*$")
	return vim.trim(line:sub(1, (last or #line + 1) - 1))
end

-- The line of a box that holds the given text, with the hashes of the right side ending at the margin.
-- A line of the left side always holds the gap, so the cursor has a place after the hashes on a line
-- without text.
function M.line_of(box, text, textwidth)
	local hashes = string.rep("#", box.width)
	if box.side == "centre" then
		return string.rep(" ", math.max(0, math.floor((textwidth - box.width) / 2))) .. hashes
	elseif box.side == "left" then
		return hashes .. M.GAP .. text
	end
	local column = math.max(0, textwidth - box.width)
	return text .. string.rep(" ", math.max(#M.GAP, column - width_of(text))) .. hashes
end

-- The columns of text beside a box.
function M.room(box, textwidth)
	return math.max(10, textwidth - box.width - #M.GAP)
end

-- The side an image link asks for with a word after the image name: left, right or center.
function M.asked_side(inner)
	local sides = { left = "left", right = "right", center = "centre" }
	for _, word in ipairs(attributes.parse(inner).words) do
		if sides[word] then
			return sides[word]
		end
	end
end

-- Whether a line holds only a link to a file.
local function is_file_link(line)
	local inner = line and line:match("^%s*|([^|]+)|%s*$")
	local name = inner and attributes.parse(inner).name
	return name ~= nil and name:match("[^|]%.%a+") ~= nil
end

-- The boxes of a buffer's lines. Rows are 1-based: link is the row of the image link, and first and
-- last are the rows of the hashes. Each box carries the link's name and its size fields.
function M.find(lines, textwidth)
	textwidth = textwidth_of(textwidth)
	local boxes = {}
	for row, line in ipairs(lines) do
		local first, last, inner = line:find("|([^|]+)|")
		local alone = first and (line:sub(1, first - 1) .. line:sub(last + 1)):match("^%s*$")
		local parsed = alone and attributes.parse(inner)
		local name = parsed and parsed.name
		local extension = name and name:match("%.(%w+)$")
		-- The links of a gallery written before galleries had files of their own stand on lines next
		-- to each other, and the hashes under the last one belong to that gallery.
		local above = lines[row - 1]
		local in_gallery = extension ~= "gallery" and is_file_link(above)
		local side, width, column
		if lines[row + 1] and not in_gallery then
			side, width, column = hashes_of(lines[row + 1], textwidth)
		end
		if extension and formats[extension:lower()] and side then
			local stop = row + 1
			while lines[stop + 1] do
				local next_side, next_width, next_column = hashes_of(lines[stop + 1], textwidth)
				local same_place = side ~= "centre" or next_column == column
				if next_side ~= side or next_width ~= width or not same_place then
					break
				end
				stop = stop + 1
			end
			table.insert(boxes, {
				link = row,
				first = row + 1,
				last = stop,
				side = side,
				width = width,
				column = column,
				name = name,
				gallery = extension:lower() == "gallery",
				link_first = first - 1,
				link_last = last,
				pixel_width = attributes.number(parsed.fields.width),
				pixel_height = attributes.number(parsed.fields.height),
				cell_width = attributes.number(parsed.fields.cellw),
				cell_height = attributes.number(parsed.fields.cellh),
				align = M.asked_side(inner),
			})
		end
	end

	return boxes
end

-- The lines of each buffer and the boxes among them, as they stood at its last change.
local snapshots = {}

-- The lines of a buffer and its boxes. They are read again only after the buffer changed, so the
-- handlers that run on each key and each move of the cursor share one read. The tables are shared
-- too, and stay as they are.
function M.snapshot(buf)
	buf = buf == 0 and vim.api.nvim_get_current_buf() or buf
	local tick = vim.api.nvim_buf_get_changedtick(buf)
	local textwidth = textwidth_of(vim.bo[buf].textwidth)
	local snapshot = snapshots[buf]
	if not snapshot or snapshot.tick ~= tick or snapshot.textwidth ~= textwidth then
		local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
		snapshot = { tick = tick, textwidth = textwidth, lines = lines, boxes = M.find(lines, textwidth) }
		snapshots[buf] = snapshot
	end
	return snapshot.lines, snapshot.boxes
end

vim.api.nvim_create_autocmd("BufWipeout", {
	group = vim.api.nvim_create_augroup("help_box_snapshots", { clear = true }),
	callback = function(event)
		snapshots[event.buf] = nil
	end,
})

-- The box among boxes whose hashes are on the given row, if any.
function M.at(boxes, row)
	for _, box in ipairs(boxes) do
		if box.side == "centre" and row >= box.first and row <= box.last then
			return nil
		end
		if row >= box.first and row <= box.last then
			return box
		end
	end
end

-- Whether an image link gives the image a size: cellw, cellh, width or height.
function M.sized(link)
	return (link.cell_width or link.cell_height or link.pixel_width or link.pixel_height) ~= nil
end

-- The side a box of the given width takes: the side its link asks for. Without one, an image with
-- a size stands on the left, with text beside it, when it leaves room for the text. Any other image
-- stands in the middle.
function M.side_for(link, width, textwidth)
	if link.align then
		return link.align
	end
	if M.sized(link) and width <= M.widest("left", textwidth) then
		return "left"
	end
	return "centre"
end

-- The widest a box on a side may be: the textwidth in the middle, and on the left or the right all
-- but the gap and ten columns for the text beside it.
function M.widest(side, textwidth)
	return side == "centre" and textwidth or (textwidth - #M.GAP - 10)
end

-- The size of a box in cells for an image of the given aspect, the width of its cells over their
-- height. cellw and cellh win over width and height, which are pixels; both keep the aspect.
-- An image without a size takes default_width columns.
function M.size(box, aspect, cell, textwidth, default_width)
	local most = M.widest(box.side, textwidth)
	local width = box.cell_width or (box.pixel_width and math.ceil(box.pixel_width / cell.width))
	local height = box.cell_height or (box.pixel_height and math.ceil(box.pixel_height / cell.height))
	if not width and not height then
		width = default_width or math.floor((textwidth - #M.GAP) / 2)
	end

	local w, h
	if width and height then
		w, h = width, width / aspect
		if h > height then
			h, w = height, height * aspect
		end
	elseif width then
		w, h = width, width / aspect
	else
		h, w = height, height * aspect
	end

	w = math.min(math.max(2, math.floor(w + 0.5)), most)
	return w, math.max(1, math.floor(h + 0.5))
end

-- Whether a line is prose: text against the left edge that is none of a modeline, a rule, a
-- heading with ~ or a *tag*, a link alone on its line, or a row of a box.
local function is_prose(line)
	if not line or not line:match("^%S") or hashes_of(line) then
		return false
	end
	return not (line:match("^vim:") or line:match("^%-%-%-") or line:find("~%s*$") or line:find("%*[^%s*]+%*%s*$") or line:match("^|[^|]+|%s*$"))
end

-- The first word of a list item, such as "-", "*" or "3.", when the text starts one. A marker alone
-- is an item without text yet.
local function list_marker(text)
	local word = text:match("^(%S+)%s") or text:match("^(%S+)$")
	if word and (word == "-" or word == "*" or word:match("^%d+[.)]$")) then
		return word
	end
end

-- Whether the last of the texts of a box's rows is in a list item: one of the texts above it, with
-- no empty text between them, starts with a list marker.
local function ends_in_item(texts)
	for index = #texts, 1, -1 do
		if texts[index] == "" then
			return false
		end
		if list_marker(texts[index]) then
			return true
		end
	end
	return false
end

-- The lines under a box that carry on its last paragraph: text against the left edge, up to a blank
-- line or a line that is something other than prose. In a list item, the indented lines under its
-- text carry on too, but for the lines of a literal block.
local function prose_under(lines, last, in_item)
	local rows = {}
	local row = last + 1
	while true do
		local line = lines[row]
		if is_prose(line) then
			in_item = in_item or list_marker(line) ~= nil
		else
			local opens_literal = #rows > 0 and (lines[row - 1]:find("%s>%w*$") or lines[row - 1]:find("^>%w*$"))
			if not (in_item and line and line:match("^%s+%S") and not line:find("##") and not opens_literal) then
				break
			end
		end
		table.insert(rows, row)
		row = row + 1
	end
	return rows
end

-- The rows a box takes under an image of the given height, for the side it is to stand on. A box
-- whose text goes on under the image takes one, so that text stands about as far from the image as
-- the text beside it. Text that ends in that row still counts, so the row stays while it holds text.
function M.spare_rows(lines, box, side, height)
	if side == "centre" then
		return 0
	end
	for row = box.first + height, box.last do
		if M.text_of(box, lines[row]) ~= "" then
			return 1
		end
	end
	return #prose_under(lines, box.last, true) > 0 and 1 or 0
end

-- The rows of a box its image fills, from the aspect of the image in cells: all of them, or all but
-- the spare one, whichever is closer to the height the image has at the width of the box.
function M.image_rows(box, aspect)
	local rows = box.last - box.first + 1
	if box.side == "centre" or rows == 1 then
		return rows
	end
	return box.width / aspect < rows - 0.5 and rows - 1 or rows
end

local function continuation(lines, box)
	if M.text_of(box, lines[box.last]) == "" then
		return {}
	end
	local texts = {}
	for row = box.first, box.last do
		table.insert(texts, M.text_of(box, lines[row]))
	end
	return prose_under(lines, box.last, ends_in_item(texts))
end

-- Lays the text of a box out again: the texts of its rows, then the lines that carry on under it.
-- Paragraphs are runs of rows with text. Each wraps in the room beside the box while there are
-- rows of the box left, and under the box at the full width. A row of the box without text, in
-- front of the text or between paragraphs, stays one.
--
-- The cursor, { row, col } as nvim_win_get_cursor gives it, is followed by the count of letters in
-- front of it, so it lands after the same letter in the new lines. With split, a new paragraph
-- starts at the cursor, as Enter does. With row_end, the cursor was at the end of a row, so an
-- empty paragraph opens there and the rest of the text stays as it was, as Enter at the end of a
-- line opens an empty line.
local function layout(box, texts, carried, textwidth, height, cursor_count, split, row_end)
	local words = require("config.core.helpreflow").words
	local room = M.room(box, textwidth)

	-- Each paragraph is its list of words. A list item has its marker, and tight when it starts on
	-- the line under the text above it, with no blank line between them. A line of text that does
	-- not start an item carries on the item above it.
	local paragraphs = {}
	local leading = 0
	local current = nil
	local function add(text)
		if text == "" then
			if not current and #paragraphs == 0 then
				leading = leading + 1
			end
			current = nil
			return
		end
		local marker = list_marker(text)
		if marker or not current then
			current = { marker = marker, tight = marker ~= nil and current ~= nil }
			table.insert(paragraphs, current)
		end
		vim.list_extend(current, words(text))
	end
	for _, text in ipairs(texts) do
		add(text)
	end
	for _, line in ipairs(carried) do
		local text = vim.trim(line)
		if text ~= "" then
			add(text)
		end
	end

	-- A split breaks the paragraph that holds the cursor in two, at the cursor's letter.
	local split_index
	if split then
		local seen = 0
		for index, paragraph in ipairs(paragraphs) do
			local letters = #table.concat(paragraph):gsub("%s", "")
			if split <= seen + letters and paragraph.marker and #paragraph == 1 then
				-- A split in a list item without text ends the list: the item becomes an empty
				-- paragraph after a blank line.
				paragraphs[index] = { "" }
				split_index = index
				break
			elseif split <= seen + letters then
				local before, after, count = {}, {}, seen
				for _, word in ipairs(paragraph) do
					local size = #word:gsub("%s", "")
					if count + size <= split then
						table.insert(before, word)
					elseif count >= split then
						table.insert(after, word)
					else
						table.insert(before, word:sub(1, split - count))
						table.insert(after, word:sub(split - count + 1))
					end
					count = count + size
				end
				before.marker, before.tight = paragraph.marker, paragraph.tight
				paragraphs[index] = before
				if paragraph.marker and split >= seen + #paragraph.marker then
					-- A split after the marker of a list item starts the next item, with the next number
					-- in a numbered list.
					local marker = paragraph.marker:gsub("^%d+", function(number)
						return tostring(tonumber(number) + 1)
					end)
					table.insert(after, 1, marker)
					after.marker, after.tight = marker, true
					table.insert(paragraphs, index + 1, after)
				elseif row_end and #after > 0 then
					table.insert(paragraphs, index + 1, after)
					table.insert(paragraphs, index + 1, { "" })
				else
					table.insert(paragraphs, index + 1, #after > 0 and after or { "" })
				end
				split_index = index + 1
				break
			end
			seen = seen + letters
		end
		if not split_index then
			table.insert(paragraphs, { "" })
			split_index = #paragraphs
		end
	end

	-- The row each paragraph starts on: in the box as { "box", n }, under it as { "under", n }, and
	-- the column its text starts at after a list marker.
	local rows, under, starts = {}, {}, {}
	local function emit(text)
		if #rows < height then
			table.insert(rows, text)
		else
			table.insert(under, text)
		end
	end

	for _ = 1, math.min(leading, height - 1) do
		emit("")
	end
	for index, paragraph in ipairs(paragraphs) do
		if index > 1 and not paragraph.tight then
			emit("")
		end
		-- The lines of a list item after its first stand under its text, after the marker.
		local hang = paragraph.marker and width_of(paragraph.marker) + 1 or 0
		local row_start = #rows < height and { "box", #rows + 1 } or { "under", #under + 1 }
		starts[index] = { row_start[1], row_start[2], hang }

		local prefix, line, used = "", {}, 0
		local function flush()
			emit(prefix .. table.concat(line, " "))
			prefix = string.rep(" ", hang)
		end
		for _, word in ipairs(paragraph) do
			local limit = #rows < height and room or textwidth
			local size = width_of(word)
			if #line == 0 then
				line, used = { word }, #prefix + size
			elseif used + 1 + size <= limit then
				table.insert(line, word)
				used = used + 1 + size
			elseif list_marker(word .. " ") and #line > 1 then
				-- A word that reads as a list marker takes the word in front of it to the next line,
				-- so that line goes on with the text rather than starting a list item.
				local previous = table.remove(line)
				flush()
				line, used = { previous, word }, #prefix + width_of(previous) + 1 + size
			else
				flush()
				line, used = { word }, #prefix + size
			end
		end
		-- An item without text keeps the space after its marker, so the text typed there follows it.
		if #paragraph == 1 and paragraph.marker then
			line[1] = line[1] .. " "
		end
		flush()
	end
	while #rows < height do
		table.insert(rows, "")
	end

	local new_lines = {}
	for _, text in ipairs(rows) do
		table.insert(new_lines, M.line_of(box, text, textwidth))
	end
	vim.list_extend(new_lines, under)

	-- The cursor goes after the same letter in the new text. A split places it itself.
	local cursor
	if cursor_count and not split then
		local seen = 0
		local function find(texts_list, first_row, start_of)
			for offset, text in ipairs(texts_list) do
				local start = start_of(text)
				if cursor_count == 0 and seen == 0 then
					return { first_row + offset - 1, start }
				end
				for at = 1, #text do
					if text:sub(at, at):match("%S") then
						seen = seen + 1
						if seen == cursor_count then
							return { first_row + offset - 1, start + at }
						end
					end
				end
			end
		end

		local box_start = function(text)
			return box.side == "left" and (text == "" and box.width or box.width + #M.GAP) or 0
		end
		cursor = find(rows, box.first, box_start) or find(under, box.first + #rows, function()
			return 0
		end)
	end

	return new_lines, cursor, split_index and starts[split_index]
end

-- The count of letters, spaces left out, in the box's text in front of the cursor, and whether
-- the cursor follows a space.
local function letters_before(box, lines, carried_rows, cursor)
	local count = 0
	local function letters(text)
		return #text:gsub("%s", "")
	end

	for row = box.first, box.last do
		if row == cursor[1] then
			local line = lines[row]
			local before = box.side == "left" and line:sub(box.width + 1, cursor[2]) or line:sub(1, cursor[2]):gsub("##+%s*$", "")
			return count + letters(before), before:match("%s$") ~= nil
		end
		count = count + letters(M.text_of(box, lines[row]))
	end
	for _, row in ipairs(carried_rows) do
		local before = lines[row]:sub(1, cursor[2])
		if row == cursor[1] then
			return count + letters(before), before:match("%s$") ~= nil
		end
		count = count + letters(lines[row])
	end
end

-- Lays out the box on the cursor's row again, in the current window, keeping the cursor on its
-- letter. With split, a new paragraph starts at the cursor. Returns true when it did anything.
function M.relayout(buf, row, options)
	options = options or {}
	local lines, boxes = M.snapshot(buf)
	local box = M.at(boxes, row)
	if not box then
		return false
	end

	local textwidth = vim.bo[buf].textwidth > 0 and vim.bo[buf].textwidth or 78
	local carried_rows = continuation(lines, box)
	local texts, carried = {}, {}
	for r = box.first, box.last do
		table.insert(texts, M.text_of(box, lines[r]))
	end
	for _, r in ipairs(carried_rows) do
		table.insert(carried, lines[r])
	end

	local cursor = options.cursor
	local count, after_space
	if cursor then
		count, after_space = letters_before(box, lines, carried_rows, cursor)
	end

	local height = box.last - box.first + 1
	local laid_box = box
	local row_end = false
	if options.split and cursor then
		local line = lines[cursor[1]]
		local text_end = box.side == "left" and #line or ((line:find("%s*##+%s*$") or #line + 1) - 1)
		row_end = cursor[2] >= text_end
	end
	local new_lines, new_cursor, start = layout(laid_box, texts, carried, textwidth, height, count, options.split and count, row_end)

	local old_last = box.last + #carried_rows
	local old = vim.list_slice(lines, box.first, old_last)

	-- After a split the cursor starts the new paragraph. A row of the box without text gets the
	-- gap after its hashes, so there is room to type.
	if options.split and start then
		local index = start[1] == "box" and start[2] or (height + start[2])
		local row = box.first + index - 1
		if start[1] == "box" and laid_box.side == "left" then
			if M.text_of(laid_box, new_lines[index]) == "" then
				new_lines[index] = string.rep("#", laid_box.width) .. M.GAP
			end
			new_cursor = { row, laid_box.width + #M.GAP + start[3] }
		else
			new_cursor = { row, start[3] }
		end
	end

	-- A space typed after a word would vanish in the wrap, so it is kept. When the text goes on
	-- after the cursor, the cursor stands between two spaces, and the next letter starts a word.
	if new_cursor and after_space and not options.split then
		local line = new_lines[new_cursor[1] - box.first + 1]
		local after = line and line:sub(new_cursor[2] + 1) or ""
		if line and (not after:match("^ ") or after:match("^ %S")) then
			if laid_box.side == "left" or new_cursor[1] > laid_box.last then
				new_lines[new_cursor[1] - box.first + 1] = line:sub(1, new_cursor[2]) .. " " .. line:sub(new_cursor[2] + 1)
			end
		end
		new_cursor = { new_cursor[1], new_cursor[2] + 1 }
	end

	if not vim.deep_equal(old, new_lines) then
		write_lines(buf, box.first, old_last, new_lines)
	end
	if new_cursor then
		local line = vim.api.nvim_buf_get_lines(buf, new_cursor[1] - 1, new_cursor[1], false)[1] or ""
		pcall(vim.api.nvim_win_set_cursor, 0, { new_cursor[1], math.min(new_cursor[2], #line) })
	end
	return true
end

-- Gives a box a new size and side: the block gets the new width and height, and the text beside it
-- wraps to the new room, carrying on under the box when it no longer fits.
function M.resize(buf, box, width, height, side)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local carried_rows = continuation(lines, box)
	-- A box that leaves the middle takes the paragraph after it beside it, as text flows around an
	-- image that a word processor stops keeping on a line of its own.
	if box.side == "centre" and side and side ~= "centre" and lines[box.last + 1] == "" then
		carried_rows = prose_under(lines, box.last + 1)
		if #carried_rows > 0 then
			table.insert(carried_rows, 1, box.last + 1)
		end
	end
	-- A box in the middle has no text beside it, so its rows give none.
	local texts, carried = {}, {}
	for r = box.first, box.side == "centre" and box.first - 1 or box.last do
		table.insert(texts, M.text_of(box, lines[r]))
	end
	for _, r in ipairs(carried_rows) do
		table.insert(carried, lines[r])
	end

	local textwidth = vim.bo[buf].textwidth > 0 and vim.bo[buf].textwidth or 78
	local laid_box = vim.tbl_extend("force", box, { width = width, side = side or box.side })
	local new_lines
	if laid_box.side == "centre" then
		-- A box in the middle has no text beside it, so the text goes under it after a blank line.
		new_lines = {}
		for _ = 1, height do
			table.insert(new_lines, M.line_of(laid_box, "", textwidth))
		end
		local under = layout(laid_box, texts, carried, textwidth, 0)
		if #under > 0 then
			table.insert(new_lines, "")
			vim.list_extend(new_lines, under)
		end
	else
		new_lines = layout(laid_box, texts, carried, textwidth, height)
	end
	local old_last = box.last + #carried_rows
	if not vim.deep_equal(vim.list_slice(lines, box.first, old_last), new_lines) then
		-- The new size is one change to undo with the edit of the link that asked for it.
		pcall(vim.cmd.undojoin)
		write_lines(buf, box.first, old_last, new_lines)
	end
	remember(buf, box.link, width, height, laid_box.side)
end

-- Turns the blank lines under the image link on row link into a block of hashes of the given size and
-- side, followed by one blank line, as the image keeps one spare line under it.
function M.convert(buf, link, blank, width, height, side)
	local textwidth = textwidth_of(vim.bo[buf].textwidth)
	local box = { side = side, width = width }
	local block = {}
	for _ = 1, height do
		table.insert(block, M.line_of(box, "", textwidth))
	end
	table.insert(block, "")
	vim.api.nvim_buf_set_lines(buf, link, link + blank, false, block)
	remember(buf, link, width, height, side)
end

-- Lays out every box of a buffer again, from the bottom up so earlier rows stay where they are.
function M.reflow(buf)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local boxes = M.find(lines)
	for index = #boxes, 1, -1 do
		local box = boxes[index]
		M.resize(buf, box, box.width, box.last - box.first + 1)
	end
end

-- The rows a reflow of prose must leave alone: the link and the hashes of every box.
function M.rows(lines)
	local rows = {}
	for row, line in ipairs(lines) do
		if hashes_only(line) then
			rows[row] = true
		end
	end
	for _, box in ipairs(M.find(lines)) do
		for row = box.link, box.last do
			rows[row] = true
		end
	end
	return rows
end

-- After an undo the buffer is left as it is, so the undone change can still be redone.
function M.after_undo(buf)
	local tree = vim.fn.undotree(buf)
	return tree.seq_cur ~= tree.seq_last
end

-- Each box has a mark from the start of its link line to the start of the line under its hashes, so
-- the mark covers every line that was put between them, and the size and side the box keeps:
-- { width, height, side }, by buffer and mark.
local box_namespace = vim.api.nvim_create_namespace("help_boxes")
local records = {}

-- The text of a line of a box without the hashes and the gap beside them, on whichever side they are.
local function without_hashes(line)
	if line:match("^##") then
		return vim.trim((line:gsub("^#+", "")))
	end
	local before = line:match("^(.-%S)%s%s%s+##+%s*$")
	if before then
		return vim.trim(before)
	end
	if hashes_only(line) then
		return ""
	end
	return vim.trim(line)
end

local function is_image_link(line)
	local first, last, inner = (line or ""):find("|([^|]+)|")
	local alone = first and (line:sub(1, first - 1) .. line:sub(last + 1)):match("^%s*$")
	local name = alone and attributes.parse(inner).name
	local extension = name and name:match("%.(%w+)$")
	return extension ~= nil and formats[extension:lower()] ~= nil
end

-- Records the size and side of the box whose link is on the given row, and marks its lines.
function remember(buf, link, width, height, side)
	buf = buf == 0 and vim.api.nvim_get_current_buf() or buf
	records[buf] = records[buf] or {}
	local found = vim.api.nvim_buf_get_extmarks(buf, box_namespace, { link - 1, 0 }, { link - 1, 0 }, {})
	local id = vim.api.nvim_buf_set_extmark(buf, box_namespace, link - 1, 0, {
		id = found[1] and found[1][1] or nil,
		end_row = link + height,
		end_col = 0,
		strict = false,
		invalidate = true,
	})
	records[buf][id] = { width = width, height = height, side = side }
end

-- Lays the lines from the row under a link to the row last out as the box its record describes.
-- The text on them stays, beside the box or under it, and so does the paragraph carrying on under
-- the box. The hashes are written new.
local function repair(buf, lines, link, last, record, textwidth)
	local texts, under = {}, {}
	for row = link + 1, last do
		local text = without_hashes(lines[row])
		if record.side == "centre" then
			if text ~= "" then
				table.insert(under, text)
			end
		else
			table.insert(texts, text)
		end
	end

	local box = { side = record.side, width = record.width }
	local carried_rows = {}
	local new_lines
	if record.side == "centre" then
		new_lines = {}
		for _ = 1, record.height do
			table.insert(new_lines, M.line_of(box, "", textwidth))
		end
		vim.list_extend(new_lines, under)
	else
		-- Rows of the box past its height are text that carries on under it.
		while #texts > record.height and texts[#texts] == "" do
			table.remove(texts)
		end
		if texts[#texts] and texts[#texts] ~= "" then
			carried_rows = prose_under(lines, last, ends_in_item(texts))
		end
		for _, row in ipairs(carried_rows) do
			table.insert(under, lines[row])
		end
		new_lines = layout(box, texts, under, textwidth, record.height)
	end

	pcall(vim.cmd.undojoin)
	write_lines(buf, link + 1, last + #carried_rows, new_lines)
	remember(buf, link, record.width, record.height, record.side)
end

-- Takes the hashes off the lines from first to last, once their image link is gone. A line of hashes
-- alone goes, and a line with text keeps the text.
local function remove_hashes(buf, lines, first, last)
	local kept = {}
	for row = first, last do
		local line = lines[row]
		if not hashes_only(line) then
			local text = without_hashes(line)
			table.insert(kept, text ~= vim.trim(line) and text or line)
		end
	end
	-- A block of hashes alone between two blank lines leaves one blank line, as there was one
	-- between the text above and the image.
	local blank = function(row)
		return lines[row] ~= nil and lines[row]:match("^%s*$") ~= nil
	end
	if #kept == 0 and blank(first - 1) and blank(last + 1) then
		last = last + 1
	end
	pcall(vim.cmd.undojoin)
	vim.api.nvim_buf_set_lines(buf, first - 1, last, false, kept)
end

-- Notes written before the hashes marked an image's cells with dots. A run of two or more dots
-- where the hashes stand, on the lines under an image link or the links of a gallery, becomes a
-- run of hashes.
function M.convert_dots(buf)
	if not vim.bo[buf].modifiable then
		return
	end

	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local function hashes(run)
		return string.rep("#", #run)
	end
	local function dots_only(line)
		return line ~= nil and line:find("%.%.") ~= nil and line:match("^[%s%.]+$") ~= nil
	end

	local row = 1
	while row <= #lines do
		if not is_image_link(lines[row]) then
			row = row + 1
		else
			local at = row + 1
			while is_image_link(lines[at]) do
				at = at + 1
			end
			while lines[at] do
				local line = lines[at]
				local new
				if dots_only(line) then
					new = line:gsub("%.", "#")
				elseif line:match("^%.%.+%s") or line:match("^%.%.+$") then
					new = line:gsub("^%.+", hashes)
				elseif line:match("%S%s%s%s+%.%.+%s*$") then
					new = line:gsub("(%.%.+)(%s*)$", function(run, space)
						return hashes(run) .. space
					end)
				elseif not (line == "" and dots_only(lines[at + 1])) then
					break
				end
				if new and new ~= line then
					write_lines(buf, at, at, { new })
				end
				at = at + 1
			end
			row = at
		end
	end
end

-- Whether a line is part of the cells an image is drawn over: a line of hashes alone, a row of a
-- box with hashes at its start or end, or an empty line between two lines of hashes in a gallery.
-- Rows are counted from zero.
function M.under_image(buf, row, line)
	if line:find("##") then
		return hashes_only(line) or line:match("^##") ~= nil or line:match("%S%s%s%s+##+%s*$") ~= nil
	end
	if line == "" and row > 0 then
		local around = vim.api.nvim_buf_get_lines(buf, row - 1, row + 2, false)
		return hashes_only(around[1]) and hashes_only(around[3])
	end
	return false
end

-- Whether a box has the size and side of its record, reaches the end of its mark, and has each of
-- its rows written as a row of that box: its hashes in their place and its text beside them.
local function whole(box, record, lines, last, textwidth)
	if box.width ~= record.width or box.last - box.first + 1 ~= record.height or box.side ~= record.side or box.last < last then
		return false
	end
	for row = box.first, box.last do
		if lines[row] ~= M.line_of(box, M.text_of(box, lines[row]), textwidth) then
			return false
		end
	end
	return true
end

-- Drops the records of a buffer's boxes, as when its file is read again and the boxes in it are not
-- the ones recorded. The next check records them as they stand.
function M.forget(buf)
	vim.api.nvim_buf_clear_namespace(buf, box_namespace, 0, -1)
	records[buf] = nil
end

-- Keeps every box of a buffer as it was laid out. A box that lost lines, or had lines put among its
-- hashes, is laid out again at its size, with the text it holds. A box whose link is gone loses its
-- hashes. A box seen for the first time is recorded as it stands.
function M.check(buf)
	buf = buf == 0 and vim.api.nvim_get_current_buf() or buf
	if not vim.api.nvim_buf_is_valid(buf) or not vim.bo[buf].modifiable or M.after_undo(buf) then
		return
	end

	local textwidth = textwidth_of(vim.bo[buf].textwidth)
	local lines, found, boxes
	local function read()
		lines, found = M.snapshot(buf)
		boxes = {}
		for _, box in ipairs(found) do
			boxes[box.link] = box
		end
	end
	read()

	records[buf] = records[buf] or {}
	local marks = vim.api.nvim_buf_get_extmarks(buf, box_namespace, 0, -1, { details = true })
	-- From the bottom up, so a change leaves the rows of the boxes above where they are.
	table.sort(marks, function(a, b)
		return a[2] > b[2]
	end)
	for _, mark in ipairs(marks) do
		-- Two marks can stand on one box after its link is written anew, so a change made for one mark
		-- can move the rows of the next. Each mark and the lines are read as they stand now.
		read()
		local id = mark[1]
		local at = vim.api.nvim_buf_get_extmark_by_id(buf, box_namespace, id, { details = true })
		local link, details = (at[1] or 0) + 1, at[3] or { invalid = true }
		local last = math.min(details.end_row or link, #lines)
		local record = records[buf][id]
		local box = boxes[link]
		if not record or details.invalid then
			vim.api.nvim_buf_del_extmark(buf, box_namespace, id)
			records[buf][id] = nil
		elseif box and whole(box, record, lines, last, textwidth) then
			-- The box is whole. Its mark follows it, as lines typed under it are not its own.
			remember(buf, link, record.width, record.height, record.side)
		elseif box or is_image_link(lines[link]) then
			repair(buf, lines, link, math.max(last, box and box.last or last), record, textwidth)
		else
			-- A new line written over the link moves the mark to the hashes. They stay while they are
			-- the hashes of a box, which is recorded below.
			local kept = false
			for _, other in ipairs(found) do
				kept = kept or (other.first <= last and other.last >= link)
			end
			if last >= link and not kept then
				remove_hashes(buf, lines, link, last)
			end
			vim.api.nvim_buf_del_extmark(buf, box_namespace, id)
			records[buf][id] = nil
		end
	end

	read()
	for _, box in ipairs(found) do
		if #vim.api.nvim_buf_get_extmarks(buf, box_namespace, { box.link - 1, 0 }, { box.link - 1, 0 }, {}) == 0 then
			remember(buf, box.link, box.width, box.last - box.first + 1, box.side)
		end
	end
end

-- The row each window's cursor was on when it last moved, so in insert mode a row of hashes is
-- passed over in the direction the cursor came from.
local cursor_rows = {}

-- Whether a row holds only an image: a row of only hashes that is not a row of a box with text
-- beside it, as a row of a box in the middle or of the hashes under a gallery.
local function image_only_row(lines, boxes, row)
	if not hashes_only(lines[row]) then
		return false
	end
	for _, box in ipairs(boxes) do
		if row >= box.first and row <= box.last and box.side ~= "centre" then
			return false
		end
	end
	return true
end

-- Keeps the cursor on the text of image boxes and galleries. On a row of a box with text beside
-- it, the cursor stays on the side of the text. A row that holds only an image is a row like any
-- other in normal mode, where the keys that edit are refused on it, and in insert mode it is
-- passed over to the next row of text in the direction of travel.
function M.keep_cursor_off_hashes()
	local win = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_win_get_buf(win)
	local cursor = vim.api.nvim_win_get_cursor(win)
	local previous = cursor_rows[win]
	cursor_rows[win] = cursor[1]
	local line = vim.api.nvim_buf_get_lines(buf, cursor[1] - 1, cursor[1], false)[1] or ""
	if not line:find("##") then
		return
	end

	local lines, boxes = M.snapshot(buf)
	local textwidth = textwidth_of(vim.bo[buf].textwidth)
	local insert = vim.fn.mode():match("^[iR]") ~= nil
	for _, box in ipairs(boxes) do
		if cursor[1] >= box.first and cursor[1] <= box.last and box.side ~= "centre" then
			local col = cursor[2]
			if box.side == "left" and #line < box.width + #M.GAP and vim.bo[buf].modifiable then
				-- A row written before rows kept their gap gets it, so the cursor has a place there.
				line = M.line_of(box, M.text_of(box, line), textwidth)
				pcall(vim.cmd.undojoin)
				write_lines(buf, cursor[1], cursor[1], { line })
			end
			if box.side == "left" then
				local start = box.width + #M.GAP
				local last = insert and #line or math.max(#line - 1, 0)
				col = math.max(col, math.min(start, last))
			else
				local hashes = (line:find("##+%s*$") or #line + 1) - 1
				col = math.min(col, math.max(hashes - 1, 0))
			end
			if col ~= cursor[2] then
				vim.api.nvim_win_set_cursor(win, { cursor[1], col })
			end
			return
		end
	end

	if not insert or not hashes_only(line) then
		return
	end

	local step = previous and previous > cursor[1] and -1 or 1
	for _, direction in ipairs({ step, -step }) do
		local row = cursor[1]
		while hashes_only(lines[row]) do
			row = row + direction
		end
		if lines[row] then
			cursor_rows[win] = row
			vim.api.nvim_win_set_cursor(win, { row, 0 })
			return
		end
	end
end

-- The keys that change the text or start insert mode in normal mode. In visual mode u and U
-- change the case of the selection, so they change the text there too.
local editing_keys = { [vim.keycode("<Del>")] = true }
for key in ("iaIAoOsScCxXdDrRpPJ~<>=."):gmatch(".") do
	editing_keys[key] = true
end
local visual_editing_keys = vim.tbl_extend("force", editing_keys, { u = true, U = true })

-- Drops a typed key that edits while the cursor is on a row that holds only an image, so the rows
-- of an image stay as the layout wrote them while the cursor moves over them.
local function refuse_key(_, typed)
	if typed == "" or vim.bo.filetype ~= "help" then
		return
	end
	local mode = vim.api.nvim_get_mode()
	local keys = mode.mode == "n" and editing_keys or (mode.mode:match("^[vV\22]") and visual_editing_keys)
	if mode.blocking or not keys or not keys[typed] or not vim.api.nvim_get_current_line():find("##") then
		return
	end
	local lines, boxes = M.snapshot(vim.api.nvim_get_current_buf())
	if not image_only_row(lines, boxes, vim.api.nvim_win_get_cursor(0)[1]) then
		return
	end
	vim.schedule(function()
		vim.api.nvim_echo({ { "The rows of an image hold no text.", "WarningMsg" } }, false, {})
	end)
	return ""
end

local refusing = false

-- Starts refusing the keys that edit on the rows of images. The refusal holds for every help
-- buffer once started.
function M.refuse_edits_on_images()
	if not refusing then
		refusing = true
		vim.on_key(refuse_key, vim.api.nvim_create_namespace("help_image_rows"))
	end
end

-- Called for 'formatexpr'. Typing beside a box is wrapped by the TextChangedI handler, so the wrap
-- nvim does at 'textwidth' is turned off there, and left to nvim everywhere else.
function M.formatexpr()
	local mode = vim.fn.mode()
	if mode ~= "i" and mode ~= "R" then
		return 1
	end

	local _, boxes = M.snapshot(0)
	return M.at(boxes, vim.v.lnum) and 0 or 1
end

-- After a change in Insert mode on a row of a box, the text is wrapped again when it no longer
-- fits beside the box, or when the hashes of the right side moved.
function M.on_text_changed(buf)
	local cursor = vim.api.nvim_win_get_cursor(0)
	local line = vim.api.nvim_buf_get_lines(buf, cursor[1] - 1, cursor[1], false)[1] or ""
	if not line:find("##") then
		return
	end

	local _, boxes = M.snapshot(buf)
	local box = M.at(boxes, cursor[1])
	if not box then
		return
	end

	local textwidth = vim.bo[buf].textwidth > 0 and vim.bo[buf].textwidth or 78
	local too_long = width_of(M.text_of(box, line)) > M.room(box, textwidth)
	local moved = box.side == "right" and line:find("##+%s*$") - 1 ~= textwidth - box.width
	if too_long or moved then
		M.relayout(buf, cursor[1], { cursor = cursor })
	end
end

-- Enter on a row of a box starts a new paragraph beside it. Elsewhere it is plain Enter.
function M.enter()
	local buf = vim.api.nvim_get_current_buf()
	local cursor = vim.api.nvim_win_get_cursor(0)
	local lines, boxes = M.snapshot(buf)
	if not M.at(boxes, cursor[1]) then
		return false
	end

	M.relayout(buf, cursor[1], { cursor = cursor, split = true })
	return true
end

-- Presses Enter at the end of the text on a row of a box, in Insert mode, so the new paragraph and
-- the text typed into it are one change to undo.
local function enter_after_text(box, row, lines)
	local line = lines[row]
	local text_end = (box.side == "left" or row > box.last) and #line or ((line:find("%s*##+%s*$") or 1) - 1)
	if text_end < #line then
		vim.api.nvim_win_set_cursor(0, { row, text_end })
		vim.api.nvim_feedkeys(vim.keycode("i<CR>"), "mi", false)
	else
		vim.api.nvim_win_set_cursor(0, { row, math.max(#line - 1, 0) })
		vim.api.nvim_feedkeys(vim.keycode("a<CR>"), "mi", false)
	end
end

-- o on a row of a box, or on its link line, starts a new paragraph after the paragraph the cursor
-- is in, in Insert mode.
function M.open_below()
	local buf = vim.api.nvim_get_current_buf()
	local cursor = vim.api.nvim_win_get_cursor(0)
	local lines, boxes = M.snapshot(buf)
	local row = cursor[1]
	local box = M.at(boxes, row)
	-- On the line of the image link, the new paragraph goes beside the image, at its top, or under
	-- an image in the middle, which has nothing beside it.
	for _, found in ipairs(box and {} or M.find(lines)) do
		if found.link == row then
			box, row = found, found.first
		end
	end
	if not box then
		return false
	end
	if box.side == "centre" then
		-- The new line starts at the left edge, not at the indent of the hashes above it.
		vim.api.nvim_win_set_cursor(0, { box.last, 0 })
		vim.api.nvim_feedkeys(vim.keycode("o<Cmd>lua vim.api.nvim_set_current_line('')<CR>"), "ni", false)
		return true
	end

	-- The new paragraph starts after the paragraph the cursor is in, as in a word processor, which
	-- may carry on under the box.
	while row < box.last and M.text_of(box, lines[row]) ~= "" and M.text_of(box, lines[row + 1]) ~= "" do
		row = row + 1
	end
	local carried_rows = continuation(lines, box)
	if row == box.last and #carried_rows > 0 then
		row = carried_rows[#carried_rows]
	end

	enter_after_text(box, row, lines)
	return true
end

-- O on the link line of a box, or in its first paragraph, opens a line above the link, and the box
-- moves down with its image. O in a later paragraph beside the box starts a new paragraph in front
-- of that one.
function M.open_above()
	local buf = vim.api.nvim_get_current_buf()
	local cursor = vim.api.nvim_win_get_cursor(0)
	local lines, boxes = M.snapshot(buf)
	local row = cursor[1]
	local box = M.at(boxes, row)
	local on_link = false
	for _, found in ipairs(box and {} or M.find(lines)) do
		if found.link == row then
			box, on_link = found, true
		end
	end
	if not box then
		return false
	end

	local start = row
	while not on_link and start > box.first and M.text_of(box, lines[start]) ~= "" and M.text_of(box, lines[start - 1]) ~= "" do
		start = start - 1
	end
	local first_paragraph = true
	for above = box.first, start - 1 do
		first_paragraph = first_paragraph and M.text_of(box, lines[above]) == ""
	end

	if on_link or box.side == "centre" or first_paragraph then
		vim.api.nvim_win_set_cursor(0, { box.link, 0 })
		vim.api.nvim_feedkeys("O", "ni", false)
		return true
	end

	-- The new paragraph opens after the paragraph above, by Enter at the end of its last row.
	local above = start - 1
	while M.text_of(box, lines[above]) == "" do
		above = above - 1
	end
	enter_after_text(box, above, lines)
	return true
end

-- Backspace at the start of the text beside a box joins it to the row above instead of eating
-- into the hashes. Elsewhere it is plain Backspace.
function M.backspace()
	local buf = vim.api.nvim_get_current_buf()
	local cursor = vim.api.nvim_win_get_cursor(0)
	local lines, boxes = M.snapshot(buf)
	local box = M.at(boxes, cursor[1])
	lines = vim.list_slice(lines)
	if not box or box.side ~= "left" or cursor[2] > box.width + #M.GAP then
		return false
	end
	if cursor[1] == box.first then
		return true
	end

	local above = cursor[1] - 1
	local above_text = M.text_of(box, lines[above])
	local text = M.text_of(box, lines[cursor[1]])
	if above_text == "" then
		-- The blank row between two paragraphs goes, and the two become one.
		lines[above] = M.line_of(box, text, vim.bo[buf].textwidth)
		lines[cursor[1]] = M.line_of(box, "", vim.bo[buf].textwidth)
	else
		above_text = above_text:sub(1, -2)
		lines[above] = M.line_of(box, above_text, vim.bo[buf].textwidth)
	end
	write_lines(buf, box.first, box.last, vim.list_slice(lines, box.first, box.last))
	local column = box.width + #M.GAP + #above_text
	vim.api.nvim_win_set_cursor(0, { above, column })
	M.relayout(buf, above, { cursor = { above, column } })
	return true
end

-- The image file under a cell of a help buffer, if the cell is on a box or on a drawn image.
function M.image_at(buf, row, col)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local dir = vim.fs.joinpath(vim.fs.dirname(vim.api.nvim_buf_get_name(buf)), "assets")
	local box_links = {}
	for _, box in ipairs(M.find(lines)) do
		box_links[box.link] = true
		local start = box.side == "left" and 0 or (lines[box.first]:find("##+%s*$") or 1) - 1
		local inside_rows = row >= box.link and row <= box.last
		local inside_cols = row == box.link or (col >= start and col < start + box.width)
		if inside_rows and inside_cols then
			return vim.fs.joinpath(dir, box.name)
		end
	end

	-- An image drawn over the blank lines under its link, as helpimages draws one: the clicked row
	-- is the link, or a blank line with only blank lines between it and the link.
	for link_row = row, 1, -1 do
		local line = lines[link_row]
		local first, last, inner = line:find("|([^|]+)|")
		local alone = first and (line:sub(1, first - 1) .. line:sub(last + 1)):match("^%s*$")
		local name = alone and not box_links[link_row] and attributes.parse(inner).name
		local extension = name and name:match("%.(%w+)$")
		if extension and formats[extension:lower()] then
			return vim.fs.joinpath(dir, name)
		end
		if not line:match("^[%s#]*$") then
			return nil
		end
	end
end

-- Opens an image file in a split on the right. Returns false when there is no such file.
function M.open_image(path)
	if not vim.uv.fs_stat(path) then
		return false
	end
	vim.cmd("rightbelow vsplit " .. vim.fn.fnameescape(path))
	return true
end

-- The buffer, row and column of the cell under the mouse, with the row counted from one and the
-- column from zero, or nil off the text of a window. The column counts cells on the screen, so it
-- holds past the end of a line too, where an image of a gallery is drawn beside a short link. The
-- fourth value is getmousepos(), and the fifth the column from the first column of the window's
-- text, as the screen shows it whatever the line is scrolled sideways.
function M.mouse_cell()
	local mouse = vim.fn.getmousepos()
	if mouse.winid == 0 or mouse.line == 0 then
		return nil
	end
	local info = vim.fn.getwininfo(mouse.winid)[1]
	local leftcol = vim.api.nvim_win_call(mouse.winid, function()
		return vim.fn.winsaveview().leftcol
	end)
	local screen_col = mouse.wincol - 1 - info.textoff
	return vim.api.nvim_win_get_buf(mouse.winid), mouse.line, screen_col + leftcol, mouse, screen_col
end

-- A click on an image opens its file in a split on the right. Any other click is a plain click.
function M.click()
	local buf, row, col, _, screen_col = M.mouse_cell()
	if not buf or vim.bo[buf].filetype ~= "help" then
		return false
	end
	-- The image drawn on the cell, and else the image whose box or link the cell is on. An image of
	-- a gallery is named by its placement, as the link names the gallery.
	local path
	local link = require("config.core.helpimages").link_at(buf, row, screen_col)
	if link then
		local line = vim.api.nvim_buf_get_lines(buf, link.row - 1, link.row, false)[1] or ""
		local name = link.image or attributes.parse(line:sub(link.first + 2, link.last - 1)).name
		path = name and vim.fs.joinpath(vim.fs.dirname(vim.api.nvim_buf_get_name(buf)), "assets", name)
	end
	path = path or M.image_at(buf, row, col)
	return path and M.open_image(path) or false
end

return M
