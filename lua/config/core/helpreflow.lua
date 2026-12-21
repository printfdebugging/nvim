-- Wraps the paragraphs of a help file again at its textwidth. A paragraph is a run of prose lines at
-- one indent, or a list item and the lines indented under its text. The contents, literal blocks,
-- headings, rules, lines that hold only links or tags, and lines laid out in columns stay as they
-- are, and a signature moves to the right margin. A link with fields, such as |file.c line=70|,
-- moves to the next line whole.

local M = {}

-- The start of a list item up to its text, such as "- " or "  3. ".
local function list_marker(line)
	return line:match("^%s*[-*]%s+") or line:match("^%s*%d+[.)]%s+")
end

local function is_prose(line)
	local first = line:find("%S")
	if not first or line:find("~%s*$") or line:find("^%s*[-=]+%s*$") or line:find("^%s*<") or line:find("^%s*vim:") then
		return false
	end

	-- Three spaces or a tab inside the text line up columns, as in the contents or a dated rule.
	local gap = line:find("   ", first, true) or line:find("\t", first, true)
	if gap and line:find("%S", gap) then
		return false
	end

	if not line:find("|", first, true) and not line:find("*", first, true) then
		return true
	end

	return line:gsub("|[^|]+|", ""):gsub("%*[^*%s]+%*", ""):find("%S") ~= nil
end

-- A link is one word, even with fields after its target as in |file.c line=70 symbol=name|.
local function link_end(text, at)
	local _, last, inner = text:find("^[^%s|]*|([^|%s][^|]*)|%S*", at)
	if not last then
		return nil
	end

	for field in inner:gmatch("%s+(%S+)") do
		if not field:find("^%w+=") then
			return nil
		end
	end

	return last
end

local function words(text)
	local found = {}
	local at = 1
	while true do
		at = text:find("%S", at)
		if not at then
			return found
		end

		local _, last = text:find("^%S+", at)
		local word = text:sub(at, last)
		if word:find("|", 1, true) then
			last = link_end(text, at) or last
			word = text:sub(at, last)
		end
		table.insert(found, word)
		at = last + 1
	end
end

-- The columns a word fills. Most words are plain ASCII, one column to a byte.
local function display_width(text)
	return text:find("[\128-\255]") and vim.api.nvim_strwidth(text) or #text
end

local function wrap(first_prefix, rest_prefix, tokens, width)
	local lines = {}
	local line = { first_prefix }
	local used = display_width(first_prefix)
	local rest_width = display_width(rest_prefix)

	for at, token in ipairs(tokens) do
		local size = display_width(token)
		if at == 1 then
			table.insert(line, token)
			used = used + size
		elseif used + 1 + size > width and list_marker(token .. " ") and #line > 2 then
			-- A word that reads as a list marker takes the word in front of it to the next line, so
			-- that line goes on with the text rather than starting a list item.
			local previous = table.remove(line):sub(2)
			table.insert(lines, table.concat(line))
			line = { rest_prefix, previous, " " .. token }
			used = rest_width + display_width(previous) + 1 + size
		elseif used + 1 + size > width then
			table.insert(lines, table.concat(line))
			line = { rest_prefix, token }
			used = rest_width + size
		else
			table.insert(line, " " .. token)
			used = used + 1 + size
		end
	end

	table.insert(lines, table.concat(line))
	return lines
end

function M.reflow(buf)
	buf = buf == 0 and vim.api.nvim_get_current_buf() or buf
	local width = vim.bo[buf].textwidth
	if width <= 0 or not vim.bo[buf].modifiable then
		return
	end

	-- The text beside an image box wraps in the room the box leaves, and the box's rows stay out of
	-- the prose below.
	local helpbox = require("config.core.helpbox")
	helpbox.reflow(buf)

	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local contents = require("config.core.helptoc").contents_region(lines) or { first = 0, last = -1 }
	local box_rows = helpbox.rows(lines)

	-- A literal block opens after a line ending in > and closes at a line starting with < or at
	-- any text against the left edge.
	local prose = {}
	local opens = {}
	local literal = false
	for row, line in ipairs(lines) do
		if literal and line:match("^%S") then
			literal = false
		end
		if not literal then
			prose[row] = (row < contents.first or row > contents.last) and not box_rows[row] and is_prose(line)
			-- Only the end of the line can hold the >, so the search starts close to it.
			opens[row] = line:find("^>%w*$") ~= nil or line:find("%s>%w*$", math.max(1, #line - 20)) ~= nil
			literal = opens[row]
		end
	end

	local changes = {}
	local row = 1
	while row <= #lines do
		if not prose[row] then
			row = row + 1
		elseif lines[row]:find("^%s*@%S+%s*$") then
			-- A signature is a name on a line of its own and the lines under it. Each line is kept
			-- whole, and the block moves so its longest line ends on the right margin.
			local last = row
			while prose[last + 1] do
				last = last + 1
			end

			local longest = 0
			for at = row, last do
				longest = math.max(longest, display_width(vim.trim(lines[at])))
			end

			local indent = string.rep(" ", math.max(0, width - longest))
			local moved = {}
			for at = row, last do
				table.insert(moved, indent .. vim.trim(lines[at]))
			end
			if not vim.deep_equal(moved, { unpack(lines, row, last) }) then
				table.insert(changes, { first = row, last = last, lines = moved })
			end
			row = last + 1
		else
			local marker = list_marker(lines[row])
			local first_prefix = marker or lines[row]:match("^%s*")
			-- A paragraph may indent its first line alone, by one tabstop of spaces, so the lines under
			-- it follow the second line, or the left edge when there is no second line.
			local rest_prefix = marker and string.rep(" ", display_width(marker)) or first_prefix
			if first_prefix == string.rep(" ", vim.bo[buf].tabstop) then
				rest_prefix = ""
			end
			if not marker and not opens[row] and prose[row + 1] and not list_marker(lines[row + 1]) then
				rest_prefix = lines[row + 1]:match("^%s*")
			end

			local last = row
			while not opens[last] and prose[last + 1] and not list_marker(lines[last + 1]) and lines[last + 1]:match("^%s*") == rest_prefix do
				last = last + 1
			end

			local text = { lines[row]:sub(#first_prefix + 1) }
			for at = row + 1, last do
				table.insert(text, lines[at])
			end
			local wrapped = wrap(first_prefix, rest_prefix, words(table.concat(text, " ")), width)
			if not vim.deep_equal(wrapped, { unpack(lines, row, last) }) then
				table.insert(changes, { first = row, last = last, lines = wrapped })
			end
			row = last + 1
		end
	end

	-- From the bottom up, so the rows of the changes still to come stay where they were read.
	for at = #changes, 1, -1 do
		local change = changes[at]
		vim.api.nvim_buf_set_lines(buf, change.first - 1, change.last, false, change.lines)
	end
end

-- The indent of a new line opened under the given row, counted from one. Under a list item, or a
-- line that goes on under its text, the new line starts at the item's marker, so the next item
-- stands beside it. Under any other line it takes that line's indent.
function M.indent(row)
	local own = vim.fn.indent(row)
	for at = row, math.max(1, row - 100), -1 do
		local line = vim.fn.getline(at)
		if not line:find("%S") then
			break
		end
		local marker = list_marker(line)
		if marker then
			if at == row or display_width(marker) == own then
				return vim.fn.indent(at)
			end
			break
		end
		if vim.fn.indent(at) ~= own then
			break
		end
	end
	return own
end

-- Enter on a list item without text ends the list: the marker goes, and the cursor moves to a new
-- line after a blank one, where the text that follows the list starts. Returns false on any other
-- line.
function M.end_empty_item()
	local row = vim.api.nvim_win_get_cursor(0)[1]
	local line = vim.api.nvim_get_current_line()
	if not line:find("^%s*[-*]%s*$") and not line:find("^%s*%d+[.)]%s*$") then
		return false
	end
	vim.api.nvim_buf_set_lines(0, row - 1, row, false, { "", "" })
	vim.api.nvim_win_set_cursor(0, { row + 1, 0 })
	return true
end

M.words = words

return M
