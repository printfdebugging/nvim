----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Write the contents of a help file out of the headings the file already carries, and build the
-- heading lines that carry the tags the contents jumps to.

local M = {}

-- The column a heading's tag and a contents link end on, which is the textwidth of the current
-- buffer, or 74 where the buffer sets none.
function M.text_width()
	local width = vim.bo.textwidth
	return width > 0 and width or 74
end

-- How long a generated tag is allowed to get. Words come off the end of a long heading until the
-- tag fits, so the tag stays short enough to type.
M.TAG_LENGTH = 60

M.CONTENTS_TITLE = "CONTENTS"

-- How far a line of the contents is indented. A dated entry sits at the first of the two and the
-- sections of that entry sit at the second, and a section that comes before any dated entry sits
-- at the first as well. One level is three spaces, the indent the rest of the config is written in.
local ENTRY_INDENT = 3
local SECTION_INDENT = 6

-- A numbered heading: "1." or "1.2", the text, the tag, and the tilde that makes Vim draw the line
-- as a heading.
local NUMBERED_HEADING = "^(%d+)%.(%d*)%s+(.-)%s+%*(%S+)%*%s*~?%s*$"

-- How many lines at the end of the buffer are searched for a "prefix=" setting.
local PREFIX_SETTING_LINES = 3

-- What every heading tag in the file starts with. Many logs share one tags file, so a section
-- called SUMMARY in two of them needs the two tags to differ. A "prefix=name" in the last lines of
-- the file sets it, and a vim modeline of the set form ignores what follows its closing colon, so
-- "vim: set ft=help: prefix=name" works. Without one it is the name of the file.
function M.tag_prefix(buf)
	buf = buf or 0
	local count = vim.api.nvim_buf_line_count(buf)
	local from = math.max(0, count - PREFIX_SETTING_LINES)
	for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, from, count, false)) do
		local prefix = line:match("prefix%s*=%s*([^%s:]+)")
		if prefix then
			return prefix
		end
	end
	return M.file_tag(buf)
end

-- The name in the tag on the first line of the buffer. Falls back to the file name, and to the
-- directory name for a file called index, which is what a log is called.
function M.file_tag(buf)
	buf = buf or 0
	local first = (vim.api.nvim_buf_get_lines(buf, 0, 1, false))[1] or ""
	local name = first:match("^%*(%S+)%*%s*$")
	if name then
		return name
	end
	local path = vim.api.nvim_buf_get_name(buf)
	if path == "" then
		return nil
	end
	local stem = vim.fn.fnamemodify(path, ":t:r")
	if stem == "index" then
		stem = vim.fn.fnamemodify(path, ":h:t")
	end
	return stem ~= "" and stem or nil
end

-- The tag for a heading: the prefix, then the words of the heading in lower case joined by
-- hyphens. A word that has nothing left once the punctuation is off is skipped.
function M.heading_tag(prefix, text)
	local tag = prefix or ""
	for word in tostring(text):gmatch("%S+") do
		local part = word:lower():gsub("[^%w#%.%+]+", "")
		if part ~= "" then
			local candidate = tag == "" and part or (tag .. "-" .. part)
			if #candidate > M.TAG_LENGTH and tag ~= "" then
				break
			end
			tag = candidate
		end
	end
	return tag ~= "" and tag or nil
end

-- The given tag, or the first numbered form of it that the buffer does not hold yet. Two sections
-- of a log can carry the same name, and two tags of the same name break the jump to either. The
-- optional one based skip_row is a line left out of the search, such as the heading being written.
function M.unique_tag(buf, tag, skip_row)
	if not tag then
		return nil
	end
	local lines = vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false)
	if skip_row then
		table.remove(lines, skip_row)
	end
	local text = table.concat(lines, "\n")
	local function taken(candidate)
		return text:find("*" .. candidate .. "*", 1, true) ~= nil
	end
	if not taken(tag) then
		return tag
	end
	local number = 2
	while taken(tag .. "-" .. number) do
		number = number + 1
	end
	return tag .. "-" .. number
end

-- How wide the text is once Vim has drawn it. At a conceal level of three the stars around a tag,
-- the bars around a contents link and the backticks around a code span are all hidden, and so is
-- the tilde that marks a heading along with the space in front of it. Those characters are what
-- make the line a help file, and they are not characters the reader sees, so a column counted in
-- bytes lands two or three places away from the column the eye reads.
local function display_width(text)
	local shown = tostring(text)
	shown = shown:gsub("%s*~%s*$", "")
	shown = shown:gsub("%*(%S+)%*", "%1")
	shown = shown:gsub("|(%S+)|", "%1")
	shown = shown:gsub("`([^`]+)`", "%1")
	return vim.fn.strdisplaywidth(shown)
end

-- The given text with the given piece set against the right edge of the line, and one space
-- between the two when they are together wider than the line. The edge is where the piece ends on
-- screen, so a tag and a contents link come out on the same column as each other.
local function align(left, right)
	local gap = math.max(1, M.text_width() - display_width(left) - display_width(right))
	return left .. string.rep(" ", gap) .. right
end

-- One numbered heading: the number, the text, and the tag against the right edge, then the tilde.
function M.heading_line(number, text, tag)
	local left = number .. " " .. vim.trim(tostring(text))
	if not tag then
		return left .. " ~"
	end
	return align(left, "*" .. tag .. "* ~")
end

-- The line the contents opens on. It carries a tag so the contents can be jumped back to, and it
-- ends there rather than in a tilde, which leaves it a line of the file rather than a heading of
-- its own.
function M.contents_line(tag)
	if not tag then
		return M.CONTENTS_TITLE
	end
	return align(M.CONTENTS_TITLE, "*" .. tag .. "*")
end

-- One line of the contents: the number, the heading, and the tag that jumps to it out on the right
-- edge. A heading carrying no tag is listed without a link, so a file that was written before the
-- tags existed still gets a contents that shows its shape.
local function contents_entry(indent, number, title, tag)
	local left = string.rep(" ", indent) .. number .. " " .. title
	if not tag then
		return left
	end
	return align(left, "|" .. tag .. "|")
end

local SECTION_QUERY = "[(h1) (h2) (h3) (column_heading)] @section"

-- What the parser calls each shape of heading. A rule of equals signs or of hyphens above the text
-- opens an entry, which in a log is one dated visit. A tilde at the end of the text marks a section
-- inside that entry, whether the text sits against the left edge or is centred.
local SECTION_LEVEL = {
	h1 = 1,
	h2 = 1,
	h3 = 2,
	column_heading = 2,
}

local function child_of_type(node, kind)
	for child in node:iter_children() do
		if child:type() == kind then
			return child
		end
	end
	return nil
end

local function tag_text(node, buf)
	local tag = node and child_of_type(node, "tag")
	if not tag then
		return nil
	end
	return (vim.treesitter.get_node_text(tag, buf):match("^%*(.*)%*$"))
end

-- Whether the line is the one a contents opens on, whatever else it carries: a tag of its own, and
-- a tilde at the end of it.
local function is_contents_line(line)
	local title = line:gsub("%s*~%s*$", ""):gsub("%*%S+%*", "")
	return vim.trim(title) == M.CONTENTS_TITLE
end

-- Every heading in the buffer in the order it appears, as a list of tables holding the one based
-- row of the heading text, the row the whole heading starts on, which is the rule of a dated entry,
-- the level, the heading text with the tag taken off, and the tag when the line carries one.
-- The parse tree is what tells a heading from a line inside a > ... < block, and a log holds
-- compiler output whose lines end in the same tilde a heading does.
function M.headings(buf)
	buf = buf or 0
	local ok, parser = pcall(vim.treesitter.get_parser, buf, "vimdoc")
	if not ok or not parser then
		return {}
	end
	local tree = parser:parse()[1]
	if not tree then
		return {}
	end
	local query = vim.treesitter.query.parse("vimdoc", SECTION_QUERY)

	local headings = {}
	local seen = {}
	for _, node in query:iter_captures(tree:root(), buf) do
		local head = child_of_type(node, "heading")
		if head then
			local row = ({ head:range() })[1] + 1
			local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
			if not seen[row] and not line:match(NUMBERED_HEADING) and not is_contents_line(line) then
				seen[row] = true
				local tag = tag_text(head, buf) or tag_text(node, buf)
				local text = vim.treesitter.get_node_text(head, buf):gsub("%*%S+%*", "")
				text = vim.trim(text:gsub("%s+", " "))
				-- A rule with a blank line under it parses as a heading with no text.
				if text ~= "" then
					table.insert(headings, {
						row = row,
						top = ({ node:range() })[1] + 1,
						level = SECTION_LEVEL[node:type()] or 1,
						text = text,
						tag = tag,
					})
				end
			end
		end
	end
	for row, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
		local major, minor, text, tag = line:match(NUMBERED_HEADING)
		if major and not seen[row] then
			local node = vim.treesitter.get_node({ bufnr = buf, pos = { row - 1, 0 } })
			while node and node:type() ~= "codeblock" do
				node = node:parent()
			end
			if not node then
				table.insert(headings, {
					row = row,
					top = row,
					level = minor == "" and 1 or 2,
					text = text,
					tag = tag,
					numbered = true,
				})
			end
		end
	end
	table.sort(headings, function(a, b)
		return a.row < b.row
	end)
	return headings
end

-- A numbered line, a heading or a line of the contents, split into the number and text, the spaces
-- after them, and the tag or link that ends the line.
local NUMBERED_LINE = "^(%s*%d+%.%d*%s+.-)(%s+)([*|]%S+[*|])%s*~?%s*$"

local LEADER_NAMESPACE = vim.api.nvim_create_namespace("helptoc_leaders")

-- Draw a row of dots over the spaces between the text of each numbered line and its tag or link,
-- leaving one space on each side. The dots are drawn over the spaces and the file keeps the spaces.
-- The optional one based first and last rows limit the drawing to those lines.
function M.draw_leaders(buf, first, last)
	buf = buf or 0
	first = first or 1
	last = last or vim.api.nvim_buf_line_count(buf)
	vim.api.nvim_buf_clear_namespace(buf, LEADER_NAMESPACE, first - 1, last)
	local ok, parser = pcall(vim.treesitter.get_parser, buf, "vimdoc")
	if ok and parser then
		parser:parse()
	end
	for offset, line in ipairs(vim.api.nvim_buf_get_lines(buf, first - 1, last, false)) do
		local row = first + offset - 1
		local left, gap = line:match(NUMBERED_LINE)
		if left and #gap >= 3 then
			local node = ok and parser and vim.treesitter.get_node({ bufnr = buf, pos = { row - 1, 0 } })
			while node and node:type() ~= "codeblock" do
				node = node:parent()
			end
			if not node then
				vim.api.nvim_buf_set_extmark(buf, LEADER_NAMESPACE, row - 1, #left + 1, {
					virt_text = { { string.rep(".", #gap - 2), "Whitespace" } },
					virt_text_pos = "overlay",
					hl_mode = "combine",
				})
			end
		end
	end
end

-- Give each heading its number, 1. 2. 3. for the first level and 2.1 2.2 for the second level
-- under the second of those. A second level heading above the first of the first level is counted
-- with the first level. Returns the count of first level headings, and of second level headings
-- under the last of them.
local function number_headings(headings)
	local entries = 0
	local sections = 0
	for _, heading in ipairs(headings) do
		if heading.level == 1 or entries == 0 then
			entries = entries + 1
			sections = 0
			heading.number = entries .. "."
		else
			sections = sections + 1
			heading.number = entries .. "." .. sections
		end
	end
	return entries, sections
end

-- The number the next heading of the given level gets when it goes in at the given one based row.
function M.next_number(buf, row, level)
	local above = {}
	for _, heading in ipairs(M.headings(buf)) do
		if heading.row < row then
			table.insert(above, heading)
		end
	end
	local entries, sections = number_headings(above)
	if level == 1 or entries == 0 then
		return (entries + 1) .. "."
	end
	return entries .. "." .. (sections + 1)
end

-- Where the contents block starts and ends, or nothing when the file has none. The block opens on
-- the CONTENTS line and runs to the last of the numbered lines under it, or to the rule under those,
-- so the blank line that follows it and everything past that stay where they are. A numbered line
-- is what is looked for rather than a particular indent, so a block written when the indent was
-- wider is still found.
local function contents_region(lines)
	for row, line in ipairs(lines) do
		if is_contents_line(line) then
			local last = row
			local scan = row + 1
			while lines[scan] do
				local under = lines[scan]
				if under:match("^%s*$") then
					scan = scan + 1
				elseif under:match("~%s*$") then
					break
				elseif under:match("^%s+%d+%.") then
					last = scan
					scan = scan + 1
				elseif under:match("^%-+%s*$") then
					last = scan
					break
				else
					break
				end
			end
			return { first = row, last = last }
		end
	end
	return nil
end

-- The contents block for the given headings: the heading of the block itself carrying the given
-- tag, then a numbered line for each entry, with the sections of one entry indented under it. An
-- entry is counted 1, 2, 3 and the sections inside the second of those are 2.1, 2.2.
function M.contents(contents_tag, headings)
	local block = { M.contents_line(contents_tag), "" }
	number_headings(headings)
	for _, heading in ipairs(headings) do
		local indent = heading.number:sub(-1) == "." and ENTRY_INDENT or SECTION_INDENT
		local text = heading.text
		if heading.level == 1 then
			-- A dated entry opens with the name of whoever wrote it, which every entry of a log
			-- repeats, so the contents lists the date on its own.
			text = text:gsub("^@%S+%s+", "")
		end
		table.insert(block, contents_entry(indent, heading.number, text, heading.tag))
	end
	table.insert(block, "")
	table.insert(block, string.rep("-", M.text_width()))
	return block
end

local function same_lines(block, lines, first)
	for offset, line in ipairs(block) do
		if line ~= lines[first + offset - 1] then
			return false
		end
	end
	return true
end

-- Write the contents of the buffer, and leave a buffer whose contents is already right exactly as
-- it is, down to the byte. Returns the row the contents starts on when it was written, and nothing
-- at all when the buffer was left alone. A file with no contents block yet gets one only when
-- create is asked for, so writing an ordinary help file adds nothing to it.
function M.update_buffer(buf, opts)
	buf = buf or 0
	opts = opts or {}
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local region = contents_region(lines)

	local headings = {}
	for _, heading in ipairs(M.headings(buf)) do
		local inside = region and heading.row >= region.first and heading.row <= region.last
		if not inside then
			table.insert(headings, heading)
		end
	end
	if #headings == 0 then
		return nil
	end

	-- A heading tag that does not start with the prefix of the file is written again from the
	-- prefix and the heading text, so changing the prefix moves every heading over to it.
	local prefix = M.tag_prefix(buf)
	local written = {}
	for _, heading in ipairs(headings) do
		if prefix and heading.numbered and heading.tag:sub(1, #prefix + 1) ~= prefix .. "-" then
			local tag = M.unique_tag(buf, M.heading_tag(prefix, heading.text), heading.row)
			local base = tag
			local number = 2
			while written[tag] do
				tag = base .. "-" .. number
				number = number + 1
			end
			heading.tag = tag
		end
		if heading.tag then
			written[heading.tag] = true
		end
	end

	-- The contents carries the name of the file as its tag, which makes it the place a link to the
	-- file lands. A file whose first line already carries that tag gives the contents a tag of its own.
	local name = M.file_tag(buf)
	local contents_tag = name
	for row, line in ipairs(lines) do
		local inside = region and row >= region.first and row <= region.last
		if name and not inside and line:find("*" .. name .. "*", 1, true) then
			contents_tag = name .. "-" .. M.CONTENTS_TITLE:lower()
		end
	end
	local block = M.contents(contents_tag, headings)

	-- The number a heading carries follows from where it stands, so a heading put in between two
	-- others moves the numbers of the ones after it.
	for _, heading in ipairs(headings) do
		if heading.numbered then
			local line = M.heading_line(heading.number, heading.text, heading.tag)
			if line ~= lines[heading.row] then
				vim.api.nvim_buf_set_lines(buf, heading.row - 1, heading.row, false, { line })
			end
		end
	end

	-- The contents is the first line of the file, so the blank lines above it are taken out.
	local blank = 0
	while lines[blank + 1] and lines[blank + 1]:match("^%s*$") do
		blank = blank + 1
	end

	if region then
		local first = region.first
		if blank == region.first - 1 then
			first = 1
		end
		if first == region.first and #block == region.last - region.first + 1 and same_lines(block, lines, first) then
			return nil
		end
		vim.api.nvim_buf_set_lines(buf, first - 1, region.last, false, block)
		return first
	end

	if not opts.create then
		return nil
	end

	table.insert(block, "")
	vim.api.nvim_buf_set_lines(buf, 0, blank, false, block)
	return 1
end

return M
