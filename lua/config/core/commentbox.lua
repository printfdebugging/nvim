----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Draw a C comment as a box, with the asterisks lined up on the right edge of the widest line.

local M = {}

-- One line of a box with the decoration taken off: the leading whitespace, one asterisk and the
-- whitespace after it, then any trailing whitespace and asterisk.
local function strip_decoration(line)
   return (line:gsub("^%s*%*?%s*", ""):gsub("%s*%*?%s*$", ""))
end

-- The box holding the given lines of text, drawn at the given indent. Blank lines are dropped, and
-- text with nothing left in it gives nil.
function M.box(text_lines, indent)
   local text = {}
   for _, line in ipairs(text_lines) do
      line = vim.trim(line)
      if line ~= "" then
         table.insert(text, line)
      end
   end
   if #text == 0 then
      return nil
   end

   local width = 0
   for _, line in ipairs(text) do
      width = math.max(width, #line)
   end

   local box = { indent .. "/" .. string.rep("*", width + 4) }
   for _, line in ipairs(text) do
      table.insert(box, indent .. " * " .. line .. string.rep(" ", width - #line + 1) .. "*")
   end
   table.insert(box, indent .. " " .. string.rep("*", width + 3) .. "/")
   return box
end

-- Where every /** ... */ block in the given lines starts and ends. A block opens on a line holding
-- nothing but /** and closes on the first line ending in */, and every line in between carries the
-- asterisk of a comment body. A run of body lines that reaches the end of the buffer without a
-- closing */ is not a block, so code below an unfinished comment stays out of it.
local function find_blocks(lines)
   local blocks = {}
   local row = 1
   while row <= #lines do
      local indent = lines[row]:match("^(%s*)/%*%*+%s*$")
      if indent and lines[row + 1] and lines[row + 1]:match("^%s*%*") then
         local scan = row + 1
         while lines[scan] and lines[scan]:match("^%s*%*") do
            if lines[scan]:match("%*/%s*$") then
               table.insert(blocks, { first = row, last = scan, indent = indent })
               break
            end
            scan = scan + 1
         end
         row = scan
      end
      row = row + 1
   end
   return blocks
end

-- The text a block holds, with the asterisks and the closing slash taken off. The foot of a box is
-- nothing but asterisks, so it comes back as no text at all.
local function block_text(lines, block)
   local text = {}
   for row = block.first + 1, block.last do
      local line = lines[row]:gsub("%*/%s*$", "")
      line = strip_decoration(line)
      if not line:match("^[%s%*]*$") then
         table.insert(text, line)
      end
   end
   return text
end

-- Redraw every /** ... */ block in the buffer as a box, and leave the blocks that are already drawn
-- that way exactly as they are, down to the byte. Returns how many blocks were redrawn, which is
-- zero for a buffer that needed nothing, and nothing was written to it in that case.
function M.reformat_buffer(buf)
   buf = buf or 0
   local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
   local blocks = find_blocks(lines)

   -- The blocks are redrawn from the last one up, so the line numbers of the ones still to come
   -- hold good however many lines a box gains or loses.
   local redrawn = 0
   for index = #blocks, 1, -1 do
      local block = blocks[index]
      local box = M.box(block_text(lines, block), block.indent)
      if box then
         local same = #box == block.last - block.first + 1
         if same then
            for offset, line in ipairs(box) do
               if line ~= lines[block.first + offset - 1] then
                  same = false
                  break
               end
            end
         end
         if not same then
            vim.api.nvim_buf_set_lines(buf, block.first - 1, block.last, false, box)
            redrawn = redrawn + 1
         end
      end
   end
   return redrawn
end

return M
