----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- The things meant to be done, as against the log, which is the things that were. A line is a box,
-- the chain the entry would be filed under, and what it is:
--
--     - [ ] office: cool: 1234 | backport the fix
--     - [x] 2026-09-15 15:04 editor: roots | dated plans
--
-- The chain is a real log path, so it both places the task under a row of the timetable and says
-- what would be written when it is done. Ticking a task appends that entry to the log with the time
-- now, and unticking takes it off again where it is still the last line of the log.

local clock = require("timelog.clock")
local config = require("timelog.config")
local log = require("timelog.log")
local stats = require("timelog.stats")

local M = {}

local LINE = "^(%s*%-%s*%[)([^%]]*)(%]%s*)(.*)$"
local WHEN = "^(%d%d%d%d%-%d%d%-%d%d)%s+(%d%d:%d%d)%s+(.*)$"

-- A line may carry a table of its own, anywhere along it, holding whatever the line needs to say
-- beyond its words. Two keys are understood here and the rest are passed through untouched:
--
--     - [ ] office: cool: 1234 | backport the fix { D = "2026-09-18", P = 4 }
--
-- The keys it understands, each with a single letter that means the same thing:
--
--     priority, P   how much it matters, from nought to five
--     deadline, D   when it is wanted by, as a day or a day and a time of it
--     on,       O   the one day it is shown on, for a thing that happens once
--     from,     DT  the day it starts being shown, for a thing that stays until it
--                   is done. Where both are given, from is the one that counts
--     to,       TO  the last day it is shown on, for a thing that stops mattering
--     every,    R   the days it comes round on, named the way a budget slot names
--                   its days: "thu", or "weekdays", or a list of them
--     at,       T   the time of day it happens at
--
-- A task that comes round is never crossed off; its box holds the number of times it has been kept:
--
--     - [3] 2026-09-15 10:04 office: cool | weekly meeting { every = "thu", at = "10:00" }
--
-- The table is read by Lua itself rather than by a parser written here, in an environment holding
-- nothing at all, so a line can describe but cannot do. A line whose table will not read is treated
-- as a line with no table.
-- The keys a task line is understood to carry, each with the single letter that stands for it.
-- Anything else is kept on the task untouched, which is what leaves room for keys of your own, so
-- the health check lists them rather than the plugin refusing them.
M.KEYS = {
   priority = "P",
   deadline = "D",
   on = "O",
   from = "DT",
   to = "TO",
   every = "R",
   at = "T",
}

-- A key by the name it is written under, or by the single letter that stands for it.
local function field(fields, name, letter)
   local held = fields[name]
   if held == nil then
      held = fields[letter]
   end
   return held
end

local function day_string(held)
   return type(held) == "string" and held:match("^%d%d%d%d%-%d%d%-%d%d") and held or nil
end

local function time_string(held)
   return type(held) == "string" and held:match("^%d%d:%d%d$") and held or nil
end

local function repeats(held)
   if type(held) == "string" or type(held) == "table" then
      return held
   end
   return nil
end

local function fields_of(text)
   local block = text:match("%b{}")
   if not block then
      return vim.trim(text), {}
   end

   local chunk = load("return " .. block, "task", "t", {})
   if not chunk then
      return vim.trim(text), {}
   end

   local ok, held = pcall(chunk)
   if not ok or type(held) ~= "table" then
      return vim.trim(text), {}
   end

   return vim.trim((text:gsub("%s*" .. vim.pesc(block), "", 1))), held
end

function M.path()
   return config.path("tasks.txt")
end

-- What would be written in the log when this task is done, which is the chain and the words joined
-- the way every other entry is.
local function entry_of(task)
   return task.chain .. ": " .. task.text
end

M.entry_of = entry_of

function M.all()
   local path = M.path()
   if not path or vim.fn.filereadable(path) == 0 then
      return {}
   end

   local found = {}

   for number, line in ipairs(vim.fn.readfile(path)) do
      local _, mark, _, rest = line:match(LINE)
      if rest then
         local on, at, body = rest:match(WHEN)
         local chain, text = (body or rest):match("^([^|]-)%s*|%s*(.*)$")

         if chain and chain ~= "" and text ~= "" then
            local words, fields = fields_of(text)
            local kept = tonumber(mark)
            table.insert(found, {
               line = number,
               kept = kept,
               done = kept and kept > 0 and on ~= nil or (not kept and vim.trim(mark) ~= ""),
               on = on,
               at = at,
               chain = chain,
               text = words,
               fields = fields,
               priority = tonumber(field(fields, "priority", "P")) or 0,
               deadline = day_string(field(fields, "deadline", "D")),
               scheduled = day_string(field(fields, "from", "DT")),
               only = day_string(field(fields, "on", "O")),
               until_day = day_string(field(fields, "to", "TO")),
               every = repeats(field(fields, "every", "R")),
               at_time = time_string(field(fields, "at", "T")),
            })
         end
      end
   end

   return found
end

-- The time of day a task sits at, which is when it was finished where it is done and the time it
-- happens at where it is not. A task with neither has no place in the order of the day.
function M.moment(task, date)
   if task.done and task.at then
      return task.at
   end
   if task.deadline and task.deadline:sub(1, 10) == date then
      return task.deadline:match("(%d%d:%d%d)$")
   end
   if task.at_time then
      return task.at_time
   end
   return nil
end

-- Which rows of the day hold what, worked out for the whole day at once rather than a row at a time.
-- What was done comes from the log and sits under the block it was finished in. What is still to do
-- comes from the task list and is dealt down the day, the first few under one block and the next few
-- under the block after, and only for a day the work could still be done on.
function M.allocate(tasks, rows, date, most, entries, seen)
   local out = {}
   for index = 1, #rows do
      out[index] = {}
   end

   local function counts(task, row)
      return stats.matches({ path = task.chain }, row.match)
   end

   -- What was done is read off the log rather than off the boxes, so a day shows what happened in it
   -- whether or not a line was ever written for it, and keeps showing it once the line is deleted.
   -- The entries of one chain in one block are one row, holding the time they came to in total and
   -- the stamp that closed the last of them.
   local held, order = {}, {}
   local grace = config.budget(date).tolerance or 10

   -- The line of the task list an entry was written from, where one was. It is what a tick from the
   -- dashboard acts on, since the log holds no line of its own.
   local function written_at(path)
      for _, task in ipairs(tasks) do
         if entry_of(task):lower() == path:lower() then
            return task.line
         end
      end
      return nil
   end

   for _, entry in ipairs(entries or {}) do
      -- The timetable reads as a clock face, so an entry sits where its stamp fell, both in the day
      -- and in the block. One that ran through midnight is drawn under the morning it ended in,
      -- while its minutes still count for the day it began.
      local over = math.floor((entry.start + entry.minutes) / (24 * 60))
      local closed = over > 0 and log.shift(entry.date, over) or entry.date

      if closed == date and not entry.slack then
         local ended = (entry.start + entry.minutes) % (24 * 60)
         local placed

         -- An entry belongs to the block the clock was in when it was closed, whatever it was about.
         -- One the block does not ask for is still part of the day, so it is shown where it happened
         -- and marked as not belonging there.
         for index, row in ipairs(rows) do
            if clock.holds(row, ended) then
               placed = index
               break
            end
            if stats.matches(entry, row.match) then
               placed = placed or index
            end
         end

         -- A block rarely ends on the minute. An entry closed just inside the next block and asked
         -- for by the one before is the block that was running finishing late, so it is drawn at the
         -- hour it was stamped and left unmarked.
         local late = false

         if placed and rows[placed].allows and stats.matches(entry, rows[placed].allows) then
            late = true
         elseif placed and placed > 1 and not stats.matches(entry, rows[placed].match) then
            local since = ended - clock.minute_of_day(rows[placed].from)
            late = since >= 0 and since <= grace and stats.matches(entry, rows[placed - 1].match)
         end

         if placed then
            local key = placed .. "\0" .. entry.path

            if not held[key] then
               held[key] = {
                  done = true,
                  -- A block that asks for nothing takes whatever the hour brought it.
                  stray = not late and rows[placed].match ~= nil and not stats.matches(entry, rows[placed].match),
                  chain = entry.task,
                  text = entry.path:sub(#entry.task + 3),
                  line = written_at(entry.path),
                  minutes = 0,
               }
               table.insert(order, { key = key, row = placed })
            end

            held[key].minutes = held[key].minutes + entry.minutes
            held[key].at = ("%02d:%02d"):format(math.floor(ended / 60), ended % 60)
         end
      end
   end

   for _, at in ipairs(order) do
      local row = held[at.key]
      if row.text == "" then
         row.text = row.chain
      end
      table.insert(out[at.row], row)
   end

   -- A task that says when it should start being shown stays out of the list until that day comes,
   -- and one that comes round only shows on the days it comes round on.
   local waiting = {}
   for _, task in ipairs(tasks) do
      -- A thing that happens once is shown on its day alone. One that waits until a day and then
      -- stays is shown from it. Where a line says both, the one that stays is what it means.
      local yet
      if task.scheduled then
         yet = date >= task.scheduled:sub(1, 10)
      elseif task.only then
         yet = date == task.only:sub(1, 10)
      else
         yet = true
      end

      if task.until_day and date > task.until_day:sub(1, 10) then
         yet = false
      end
      local round = not task.every or stats.applies({ days = task.every }, date)

      if date >= log.today() and not task.done and yet and round and not (seen or {})[task] then
         table.insert(waiting, task)
      end
   end

   -- What matters most first, and among equals what is wanted soonest. A task with neither says
   -- nothing about itself and keeps the order it was written in.
   table.sort(waiting, function(one, other)
      if one.priority ~= other.priority then
         return one.priority > other.priority
      end
      if (one.deadline or "") ~= (other.deadline or "") then
         return (one.deadline or "9999") < (other.deadline or "9999")
      end
      return one.line < other.line
   end)

   local taken = {}

   -- The day is dealt from where it stands. What is still to do belongs under the block the clock is
   -- in and the ones after it, and a block already gone shows only what was done in it. The block
   -- just ended still counts as the one in hand while the clock is within the tolerance of it, which
   -- is the same grace ticking a task is given.
   local standing = date == log.today() and clock.now(rows)
   local first = standing and standing.index or 1

   if standing and first > 1 and standing.passed <= (config.budget(date).tolerance or 10) then
      first = first - 1
   end

   for index = first, #rows do
      local row = rows[index]
      local room = most or 3

      for _, task in ipairs(waiting) do
         if not taken[task] and counts(task, row) then
            -- A thing that happens at a time of day is never crowded out by a list of things that
            -- happen at no time at all.
            if M.moment(task, date) then
               taken[task] = true
               table.insert(out[index], task)
            elseif room > 0 then
               taken[task] = true
               table.insert(out[index], task)
               room = room - 1
            end

            -- A task is dealt to one day only, so the days after it show what is left rather than
            -- the same few again. One that comes round is never used up, since it is due afresh on
            -- every day it comes round on.
            if taken[task] and seen and not task.every then
               seen[task] = true
            end
         end
      end
   end

   -- The block reads as a piece of the day: what has a time sits in time order, and what has none
   -- follows it. A task finished takes the time it was finished at, so it moves into place as it is
   -- ticked rather than staying where it was written.
   for _, held in ipairs(out) do
      table.sort(held, function(one, other)
         local a, b = M.moment(one, date), M.moment(other, date)
         if (a ~= nil) ~= (b ~= nil) then
            return a ~= nil
         end
         if a and a ~= b then
            return a < b
         end
         if one.priority ~= other.priority then
            return one.priority > other.priority
         end
         return one.line < other.line
      end)
   end

   return out
end

-- When a task is wanted, which for one that comes round is the time of day it happens at on the day
-- it is being shown for.
local function wanted_at(task, date)
   if task.deadline then
      return task.deadline
   end
   if task.at_time then
      return date .. " " .. task.at_time
   end
   return nil
end

-- How long is left before a task is wanted, in minutes, and nothing where it names no day. A
-- deadline carrying a time of day is measured to that minute, and one without it to the end of the
-- day it names, because a day without an hour means any time that day will do.
function M.left(task, from, now)
   local when = wanted_at(task, from)
   if not when then
      return nil
   end

   local day = when:sub(1, 10)
   local at = when:match("(%d%d):(%d%d)$") and when:match("(%d%d:%d%d)$")

   local wanted = math.floor((log.noon(day) - log.noon(from)) / 86400 + 0.5) * 1440
   if at then
      wanted = wanted + tonumber(at:sub(1, 2)) * 60 + tonumber(at:sub(4, 5))
   else
      wanted = wanted + 1439
   end

   return wanted - (now or 0), at ~= nil
end

-- A task that comes round carries no day on its line, so whether it was kept on a given day is a
-- fact of the log rather than of the line. The last entry of that day which reads as the task says
-- it was, and the stamp that closed the entry is the time it was finished at.
function M.settle(tasks, entries, date)
   for _, task in ipairs(tasks) do
      if task.every then
         local wanted = entry_of(task):lower()

         for _, entry in ipairs(entries) do
            if entry.date == date and entry.path:lower() == wanted then
               task.done = true
               task.on = date
               local ended = (entry.start + entry.minutes) % (24 * 60)
               task.at = ("%02d:%02d"):format(math.floor(ended / 60), ended % 60)
            end
         end
      end
   end

   return tasks
end

-- The time already spent on a task, which is every entry of the log that reads as this one.
function M.spent(task, entries)
   local wanted = entry_of(task):lower()
   local minutes = 0

   for _, entry in ipairs(entries) do
      if entry.path:lower() == wanted then
         minutes = minutes + entry.minutes
      end
   end

   return minutes
end

----------------------------------------------------------------------
-- Writing the log from the box
----------------------------------------------------------------------

local STAMP = "^(%d%d%d%d%-%d%d%-%d%d %d%d:%d%d [+-]%d%d%d%d): (.*)$"

local function log_lines()
   local path = config.timelog()
   if not path or vim.fn.filereadable(path) == 0 then
      return nil, nil
   end
   return path, vim.fn.readfile(path)
end

-- Whether the file ends in a newline. A log written by hand may not, and a line appended to such a
-- file would otherwise join the one before it.
local function ends_clean(path)
   local file = io.open(path, "rb")
   if not file then
      return true
   end

   local size = file:seek("end")
   if size == 0 then
      file:close()
      return true
   end

   file:seek("set", size - 1)
   local last = file:read(1)
   file:close()
   return last == "\n"
end

-- The text of the entry the log ends on, with its stamp taken off.
local function last_entry()
   local _, lines = log_lines()
   for i = #(lines or {}), 1, -1 do
      if vim.trim(lines[i]) ~= "" then
         local _, held = lines[i]:match(STAMP)
         return held
      end
   end
   return nil
end

-- The entry with the time now on the end of the log. A stamp closes an entry, so ticking a task
-- says that everything since the line above it went on this.
local function append(text)
   local path = log_lines()
   if not path then
      vim.notify("timelog: no log.txt to write to", vim.log.levels.ERROR)
      return nil
   end

   local line = os.date("%Y-%m-%d %H:%M %z") .. ": " .. text
   local file = io.open(path, "ab")

   if not file then
      vim.notify("timelog: cannot write log.txt", vim.log.levels.ERROR)
      return nil
   end

   file:write(ends_clean(path) and "" or "\n", line, "\n")
   file:close()

   return os.date("%Y-%m-%d"), os.date("%H:%M")
end

-- The entry taken off the end of the log, where the end of the log is still that entry. Anything
-- logged since is left alone, because taking a line out of the middle would move the time it
-- measured onto whatever follows it.
local function retract(text)
   local path, lines = log_lines()
   if not path then
      return false
   end

   for i = #lines, 1, -1 do
      if vim.trim(lines[i]) ~= "" then
         local _, held = lines[i]:match(STAMP)
         if held ~= text then
            return false
         end
         table.remove(lines, i)
         vim.fn.writefile(lines, path)
         return true
      end
   end

   return false
end

-- The rows of the schedule the clock is close enough to for a task of theirs to be the thing that
-- has just finished. That is the row the clock is in, and the one either side of it where the clock
-- is within the tolerance of the boundary, because a block rarely ends on the minute.
local function rows_now()
   local today = log.today()
   local rows = stats.schedule_for(config.schedule(today), today)
   local standing = clock.now(rows)

   if not standing then
      return {}
   end

   local tolerance = config.budget(today).tolerance or 10
   local near = { standing.row }

   if standing.passed <= tolerance then
      table.insert(near, rows[(standing.index - 2) % #rows + 1])
   end
   if standing.left <= tolerance then
      table.insert(near, rows[standing.index % #rows + 1])
   end

   return near
end

-- Whether a chain is one of the blocks the clock is standing in or beside. Ticking a task the day
-- has not reached says nothing about the time since the last stamp, so it is not written down.
local function due_now(chain)
   for _, row in ipairs(rows_now()) do
      if stats.matches({ path = chain }, row.match) then
         return true, row
      end
   end
   return false
end

-- Tick one line of the task list, or untick it. Ticking writes the day and the time it happened on
-- and puts the entry in the log. Unticking takes both away.
local function toggle_line(buf, row)
   local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""

   local head, mark, gap, rest = line:match(LINE)
   if not head then
      return
   end

   local on, at, body = rest:match(WHEN)
   local chain, text = (body or rest):match("^([^|]-)%s*|%s*(.*)$")

   local fields = {}
   if chain then
      text, fields = fields_of(text)
   end

   if not chain or chain == "" or text == "" then
      vim.notify("timelog: this line is not a task", vim.log.levels.WARN)
      return
   end

   local entry = chain .. ": " .. text
   local made

   local kept = tonumber(mark)
   local ticking
   if field(fields, "every", "R") then
      ticking = last_entry() ~= entry
   elseif kept then
      ticking = not on or on ~= os.date("%Y-%m-%d")
   else
      ticking = vim.trim(mark) == ""
   end

   if ticking then
      if not due_now(chain) then
         local wanted = {}
         for _, row in ipairs(rows_now()) do
            table.insert(wanted, ("%s until %s is %s"):format(row.from, row.to, row.label or "unnamed"))
         end

         vim.notify(("timelog: %s was left alone. %s"):format(chain, #wanted > 0 and table.concat(wanted, ", and ") or "no block covers this hour"), vim.log.levels.WARN)
         return
      end

      local day, time = append(entry)
      if not day then
         return
      end

      -- A task that comes round is never crossed off, and carries no day either, because it happens
      -- again. Its box counts the times it has been kept, and the log holds when each of them was.
      if field(fields, "every", "R") then
         made = head .. tostring((kept or 0) + 1) .. gap .. (body or rest)
      else
         made = head .. "x" .. gap .. day .. " " .. time .. " " .. (body or rest)
      end
      vim.notify("timelog: logged " .. entry)
   else
      if (on or field(fields, "every", "R")) and not retract(entry) then
         vim.notify("timelog: not the last entry of the log, so it was left there", vim.log.levels.WARN)
      end

      local box = kept and kept > 1 and tostring(kept - 1) or " "
      made = head .. box .. gap .. (body or rest)
   end

   vim.api.nvim_buf_set_lines(buf, row - 1, row, false, { made })

   local buffer = vim.fn.bufnr(config.timelog())
   if buffer ~= -1 and vim.api.nvim_buf_is_loaded(buffer) then
      vim.api.nvim_buf_call(buffer, function()
         vim.cmd("checktime")
      end)
   end
end

function M.toggle()
   toggle_line(vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0)[1])
end

-- Tick a line of the task list from somewhere else, naming it by the number it has in the file. The
-- file is written, because the window it belongs to may not be the one being looked at.
function M.toggle_at(number)
   local path = M.path()
   if not path then
      return
   end

   local buf = vim.fn.bufadd(path)
   vim.fn.bufload(buf)

   local before = vim.api.nvim_buf_get_lines(buf, number - 1, number, false)[1]
   toggle_line(buf, number)

   if vim.api.nvim_buf_get_lines(buf, number - 1, number, false)[1] ~= before then
      vim.api.nvim_buf_call(buf, function()
         vim.cmd("silent write")
      end)
   end
end

return M
