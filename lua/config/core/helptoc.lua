----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Write the contents of a help file out of the headings the file already carries, and build the
-- heading lines that carry the tags the contents jumps to.

local M = {}

-- The column the prose and the centred heading text live in, and the column a heading's tag and a
-- contents link end on. A heading reaches further right than the prose so its tag has room of its
-- own out of the way of the text.
M.TEXT_WIDTH = 74
M.LINE_WIDTH = 120

-- How long a generated tag is allowed to get. Words come off the end of a long heading until the
-- tag fits, so the tag stays short enough to type.
M.TAG_LENGTH = 60

M.CONTENTS_TITLE = "CONTENTS"

-- How far a line of the contents is indented. A dated entry sits at the first of the two and the
-- sections of that entry sit at the second, and a section that comes before any dated entry sits
-- at the first as well. One level is three spaces, the indent the rest of the config is written in.
local ENTRY_INDENT = 3
local SECTION_INDENT = 6

-- The name in the tag on the first line of the buffer, which every tag in the file is prefixed
-- with. Many logs share one tags file, so a section called SUMMARY in two of them needs the two
-- tags to differ. Falls back to the file name, and to the directory name for a file called index,
-- which is what a log is called.
function M.tag_prefix(buf)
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
-- of a log can carry the same name, and two tags of the same name break the jump to either.
function M.unique_tag(buf, tag)
   if not tag then
      return nil
   end
   local text = table.concat(vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false), "\n")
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
   local gap = math.max(1, M.LINE_WIDTH - display_width(left) - display_width(right))
   return left .. string.rep(" ", gap) .. right
end

-- The two lines of a dated entry: the rule, then the name and the date with the tag on the right.
-- The rule runs the whole width of the line, so it reaches as far as the tag that follows it.
function M.entry_lines(user, date, tag)
   local left = "@" .. user
   local pad = math.max(1, M.TEXT_WIDTH - display_width(left) - display_width(date))
   local line = left .. string.rep(" ", pad) .. date
   if tag then
      line = align(line, "*" .. tag .. "*")
   end
   return { string.rep("-", M.LINE_WIDTH), line }
end

-- One section heading: the text against the left edge, then the tag out at the right edge, then
-- the tilde that makes Vim draw the line as a heading. The tilde is the last thing on the line and
-- the tag comes before it, which is the one order the parser reads as a heading. The whole width
-- of the line is left for the heading and its tag, so both have room to say what they mean.
function M.section_line(text, tag)
   local title = vim.trim(tostring(text))
   if title == "" then
      return "~"
   end
   if not tag then
      return title .. " ~"
   end
   return align(title, "*" .. tag .. "* ~")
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
         if not seen[row] then
            seen[row] = true
            local tag = tag_text(head, buf) or tag_text(node, buf)
            local text = vim.treesitter.get_node_text(head, buf):gsub("%*%S+%*", "")
            text = vim.trim(text:gsub("%s+", " "))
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
   return headings
end

-- Whether the line is the one a contents opens on, whatever else it carries: a tag of its own, and
-- a tilde at the end of it.
local function is_contents_line(line)
   local title = line:gsub("%s*~%s*$", ""):gsub("%*%S+%*", "")
   return vim.trim(title) == M.CONTENTS_TITLE
end

-- Where the contents block starts and ends, or nothing when the file has none. The block opens on
-- the CONTENTS line and runs to the last of the numbered lines under it, so the blank line that
-- follows it and everything past that stay where they are. A numbered line is what is looked for
-- rather than a particular indent, so a block written when the indent was wider is still found.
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
            else
               break
            end
         end
         return { first = row, last = last }
      end
   end
   return nil
end

-- The contents block for the given headings: the heading of the block itself, then a numbered line
-- for each entry, with the sections of one dated entry indented under it and a blank line between
-- entries. An entry is counted 1, 2, 3 and the sections inside the second of those are 2.1, 2.2.
function M.contents(prefix, headings)
   local contents_tag = prefix and (prefix .. "-" .. M.CONTENTS_TITLE:lower()) or nil
   local block = { M.contents_line(contents_tag), "" }
   local entries = 0
   local sections = 0
   for _, heading in ipairs(headings) do
      if heading.level == 1 then
         if entries > 0 then
            table.insert(block, "")
         end
         entries = entries + 1
         sections = 0
         -- A dated entry opens with the name of whoever wrote it, which every entry of a log
         -- repeats, so the contents lists the date on its own.
         local text = heading.text:gsub("^@%S+%s+", "")
         table.insert(block, contents_entry(ENTRY_INDENT, entries .. ".", text, heading.tag))
      elseif entries == 0 then
         -- A section above the first entry stands on its own and is counted with the entries.
         entries = entries + 1
         table.insert(block, contents_entry(ENTRY_INDENT, entries .. ".", heading.text, heading.tag))
      else
         sections = sections + 1
         local number = entries .. "." .. sections
         table.insert(block, contents_entry(SECTION_INDENT, number, heading.text, heading.tag))
      end
   end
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

   local block = M.contents(M.tag_prefix(buf), headings)

   if region then
      if #block == region.last - region.first + 1 and same_lines(block, lines, region.first) then
         return nil
      end
      vim.api.nvim_buf_set_lines(buf, region.first - 1, region.last, false, block)
      return region.first
   end

   if not opts.create then
      return nil
   end

   -- A new block goes in above the first heading, which leaves the name of the file and anything
   -- else the file opens with where they are.
   local at = headings[1].top - 1
   table.insert(block, "")
   vim.api.nvim_buf_set_lines(buf, at, at, false, block)
   return at + 1
end

return M
