----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- The dashboard, drawn with volt. Four panels fill the window, split by a dim cross. The left half
-- is what to do and how far along it is, the right half is how it has actually gone: a square for
-- every day of the year above, and every hour of the period against the schedule below.

local clock = require("timelog.clock")
local config = require("timelog.config")
local highlights = require("timelog.highlights")
local log = require("timelog.log")
local stats = require("timelog.stats")
local tasklist = require("timelog.tasklist")
local volt = require("volt")
local widget = require("volt.ui")

local M = {}

local XPAD = 2
local HEADER_ROWS = 3
-- More rows than a month has days, so the hour grid is always a row a day.
local HOUR_ROWS = 40

local PERIODS = { "day", "week", "month" }

-- A heavy rule for the part of a meter that is lit and a light one for the rest. Both sit on the
-- middle of the line and tile without a seam, so a meter is one unbroken bar of the height of a
-- rule rather than a wall of full cells.
local BLOCK = "━"
local RAIL = "─"
local BULLET = "•"

-- The widest label a goal is given before it is cut. Some of them run long, so this is wider than
-- the words alone would ask for.
local LABEL = 22

-- The sign column and the padding leave a few columns of air down the left of everything drawn, so
-- the rules stop the same distance short of the right edge rather than running into it.
local RULE_INSET = 4

local namespace = vim.api.nvim_create_namespace("timelog")

local view = { period = "day", date = nil, buf = nil, win = nil }
local data = {}
local size = { width = 100, inner = 96 }

----------------------------------------------------------------------
-- Small pieces of text
----------------------------------------------------------------------

-- Past a hundred hours the odd minutes say nothing, so a month of office work reads as 240h rather
-- than as 240h13m.
local function hm(minutes)
   minutes = math.floor(minutes + 0.5)
   if minutes < 60 then
      return minutes .. "m"
   end
   local hours = math.floor(minutes / 60)
   local rest = minutes % 60
   if rest == 0 or hours >= 100 then
      return hours .. "h"
   end
   return string.format("%dh:%02dm", hours, rest)
end

local function fit(text, width)
   text = tostring(text)
   local strwidth = vim.api.nvim_strwidth(text)
   if strwidth > width then
      return vim.fn.strcharpart(text, 0, math.max(0, width - 1)) .. "…"
   end
   return text .. string.rep(" ", math.max(0, width - strwidth))
end

-- The text with the padding shared either side of it, so a column of them reads as centred.
local function centre(text, width)
   local room = math.max(0, width - vim.api.nvim_strwidth(text))
   local left = math.floor(room / 2)
   return string.rep(" ", left) .. text .. string.rep(" ", room - left)
end

local function pad_left(text, width)
   return string.rep(" ", math.max(0, width - vim.api.nvim_strwidth(text))) .. text
end

local function blank()
   return { { "" } }
end

-- How many cells a mark is actually drawn in. Neovim reports one for most nerd font glyphs, but a
-- terminal sometimes draws them in two, and then every row carrying a mark sits a column right of
-- the rows without one. Setting wide in the marks table says so.
local function drawn_width(mark)
   if mark == nil or mark == " " or mark == "" then
      return vim.api.nvim_strwidth(mark or "")
   end
   if data.marks and data.marks.wide then
      return 2
   end
   return vim.api.nvim_strwidth(mark)
end

-- The cell every mark is given, which is the widest of them.
local function mark_width()
   local width = 1
   for name, mark in pairs(data.marks or {}) do
      if name ~= "wide" then
         width = math.max(width, drawn_width(mark))
      end
   end
   return width
end

-- The widest gap that still leaves a grid of so many columns inside the panel. The marks are small,
-- so they are given all the room the panel can spare.
local function spacing(columns, reserved)
   local mark = mark_width()
   for gap = 2, 1, -1 do
      if reserved + columns * (mark + gap) <= size.inner then
         return string.rep(" ", gap)
      end
   end
   return ""
end

-- A mark in a cell of its own, padded out to the width the grid gives every cell.
local function cell_of(mark, width)
   return mark .. string.rep(" ", math.max(0, width - drawn_width(mark)))
end

-- The line cut to a width, chunk by chunk. Every panel is padded to the same width, so one line
-- running long would push the panel beside it out of true.
local function clamp(line, width)
   -- A line carrying a fill is drawn on a strip, and the strip stops the same distance short of the
   -- right edge as the rules do. The content is cut to that shorter width so the strip cannot be
   -- pushed into the margin by a long row.
   local budget = line.fill and width - RULE_INSET or width
   local left = budget
   local cut = {}

   for _, chunk in ipairs(line) do
      if left <= 0 then
         break
      end
      local strwidth = vim.api.nvim_strwidth(chunk[1])
      if strwidth <= left then
         table.insert(cut, chunk)
         left = left - strwidth
      else
         table.insert(cut, { vim.fn.strcharpart(chunk[1], 0, left), chunk[2] })
         left = 0
      end
   end

   table.insert(cut, { string.rep(" ", left), line.fill })

   if line.fill then
      table.insert(cut, { string.rep(" ", width - budget) })
   end

   return cut
end

----------------------------------------------------------------------
-- Meters
----------------------------------------------------------------------

-- A run of cells, the first part of it lit and the rest left on a rail. A track drawn in lit cells
-- too would turn a stack of meters into one solid slab.
local function meter(share, width, hl)
   local lit = math.floor(width * math.max(0, math.min(100, share)) / 100 + 0.5)
   return {
      { string.rep(BLOCK, lit), hl },
      { string.rep(RAIL, width - lit), "TimelogTrack" },
   }
end

-- Each unbroken run drawn to scale with a gap between them, so a day worked in one sitting is one
-- long bar and a day worked in eight is a comb.
local function run_strip(row, width)
   local span = math.max(row.target, row.done, 1)
   local line = {}
   local left = width

   for _, run in ipairs(row.runs) do
      if left <= 0 then
         break
      end
      local cells = math.max(1, math.min(left, math.floor(run / span * width + 0.5)))
      local hl = run >= (row.stretch or 0) and "TimelogGreen" or "TimelogYellow"
      table.insert(line, { string.rep(BLOCK, cells), hl })
      left = left - cells
      if left > 0 then
         table.insert(line, { " " })
         left = left - 1
      end
   end

   if left > 0 then
      table.insert(line, { string.rep(" ", left) })
   end

   return line
end

----------------------------------------------------------------------
-- The panels and the cross between them
----------------------------------------------------------------------

-- A heading is a strip of raised background rather than a word with a glyph in front of it, so the
-- eye finds the top of a panel without anything loud on the line.
local function heading(title)
   return { { " " .. title:upper() .. " ", "TimelogHeading" } }
end

-- A heading inside a panel, for a second thing shown under the first. It is the same strip the
-- panel itself is headed with, so the two read as headings of the same kind.
local function subheading(title, trailer)
   local line = heading(title)
   if trailer then
      table.insert(line, { "   " })
      vim.list_extend(line, trailer)
   end
   return line
end

-- The heading, the rule under it and the blank after it are three rows of the panel's own, so a
-- panel is never shorter than its content however few rows it was asked for.
local function panel(title, lines, rows, trailer)
   rows = math.max(rows or 0, #lines + 3)

   local head = heading(title)

   if trailer then
      local room = 0
      for _, chunk in ipairs(trailer) do
         room = room + vim.api.nvim_strwidth(chunk[1])
      end
      table.insert(head, { string.rep(" ", math.max(2, size.inner - RULE_INSET - room - vim.api.nvim_strwidth(head[1][1]))) })
      vim.list_extend(head, trailer)
   end

   local body = {
      clamp(head, size.inner),
      { { string.rep("╌", size.inner - RULE_INSET), "TimelogFrame" } },
      clamp(blank(), size.inner),
   }

   for _, line in ipairs(lines) do
      if #body >= rows then
         break
      end
      table.insert(body, clamp(line, size.inner))
   end

   while #body < rows do
      table.insert(body, { { string.rep(" ", size.inner) } })
   end

   return body
end

local function row_of(left, right)
   local lines = {}
   for i = 1, #left do
      local line = vim.deepcopy(left[i])
      table.insert(line, { " │ ", "TimelogFrame" })
      vim.list_extend(line, right[i])
      table.insert(lines, line)
   end
   return lines
end

-- What each mark means, written along the heading of a grid rather than above it, which leaves the
-- rows underneath for the grid itself. The three say the same thing in both grids.
local function legend()
   local width = mark_width()
   return {
      { cell_of(data.marks[4], width) .. " ", "TimelogGreen" },
      { "on plan   ", "commentfg" },
      { cell_of(data.marks[2], width) .. " ", "TimelogRed" },
      { "off plan   ", "commentfg" },
      { cell_of(data.marks[1], width) .. " ", "TimelogDim" },
      { "nothing logged   ", "commentfg" },
      { cell_of(data.marks.unplanned, width) .. " ", "TimelogTrack" },
      { "no plan", "commentfg" },
   }
end

----------------------------------------------------------------------
-- The timetable
----------------------------------------------------------------------

-- What a row of the schedule is worth once it has been through: green where the time under it went
-- on what it asked for, red where it did not, and dim where nothing was written down at all.
local function kept(tally)
   if not tally or tally.logged == 0 then
      return "TimelogTrack", data.marks[1]
   end

   local share = tally.agreed / tally.logged
   local level = share >= 0.7 and 4 or (share >= 0.4 and 3 or 2)
   return highlights.LEVELS[level], data.marks[level]
end

-- Whether two rows name a group in common. Either may name one group or a list of them.
local function shares_group(one, other)
   one = type(one) == "string" and { one } or one or {}
   other = type(other) == "string" and { other } or other or {}

   for _, name in ipairs(one) do
      for _, against in ipairs(other) do
         if name == against then
            return true
         end
      end
   end
   return false
end

-- How much a task matters, shown in the colour of its box: the ones that will hurt to leave stand
-- out from the ones that will not.
local function priority_hl(priority)
   if priority >= 4 then
      return "TimelogRed"
   elseif priority >= 2 then
      return "TimelogYellow"
   end
   return "TimelogTrack"
end

-- How long is left before a task is wanted, at the end of its line. Under a day it is written as
-- hours, so a deadline this afternoon says so, and past its time it is written as a negative number,
-- which is the plainest way to say it is late.
local function deadline_of(task, date)
   local minutes, timed = tasklist.left(task, date, view.date == log.today() and clock.minute_now() or 0)
   if not minutes then
      return { "      " }
   end

   local text
   if minutes < 0 then
      text = "-" .. hm(-minutes)
   elseif minutes < 1440 and timed then
      text = hm(minutes)
   else
      local days = math.floor(minutes / 1440)
      text = days == 0 and "today" or days .. "d"
   end

   local hl = minutes < 0 and "TimelogRed" or (minutes <= 2 * 1440 and "TimelogYellow" or "commentfg")
   return { pad_left(text, 6), hl }
end

local function timetable()
   -- The clock only stands in a row on the day it is running through. Stepping back to a past day
   -- shows the shape that day had, with everything in it already gone.
   local standing = view.date == log.today() and clock.now(data.schedule) or nil

   -- How long the block the row is asking for has already run, written on the row itself. Only a
   -- row asking for a stretch gets it, since a row with nothing to reach has nothing to report.
   local run_text, run_hl
   if standing and standing.row.match and #standing.row.match > 0 then
      local wanted
      for _, slot in ipairs(data.protected) do
         if not wanted and slot.stretch and shares_group(slot.group, standing.row.group) then
            wanted = slot.stretch
         end
      end

      if wanted then
         local recent = stats.between(data.entries, log.shift(view.date, -1), view.date)
         local run = stats.trailing(recent, standing.row.match, data.budget.tolerance)
         run_text = (" (%s)"):format(hm(run))
         run_hl = run >= wanted and "TimelogGreen" or (run > 0 and "TimelogYellow" or "TimelogRed")
      end
   end
   local tally = stats.plan(data.entries, data.rows_for, view.date)
   -- What is still to do is dealt out day by day, so a day ahead shows what the days before it had
   -- no room for rather than the same few tasks over again. The days between today and the one being
   -- looked at are dealt first, and only what they left over reaches this one.
   local most = config.tasks_shown()
   local seen = {}
   local day = log.today()

   while day < view.date do
      tasklist.allocate(data.tasklist, data.rows_for(day), day, most, data.entries, seen)
      day = log.shift(day, 1)
   end

   local waiting = tasklist.allocate(data.tasklist, data.schedule, view.date, most, data.entries, seen)
   local lines = {}
   local width = size.inner - 27
   local passed = true

   for index, row in ipairs(data.schedule) do
      local here = standing and standing.index == index
      if here then
         passed = false
      end

      local hl, mark = "normal", " "
      if here then
         hl, mark = "TimelogPurple", data.marks.now
      elseif passed then
         hl, mark = kept(tally[index])
      end

      -- A row is locked when every group in it is one a protected slot asks for. A block that could
      -- legitimately be something unprotected is not spoken for, however good the rest of it is, so
      -- a buffer holding reading beside chores stays open.
      local named = type(row.group) == "string" and { row.group } or row.group or {}
      local locked = #named > 0

      for _, name in ipairs(named) do
         local held = false
         for _, slot in ipairs(data.protected) do
            held = held or shares_group(slot.group, name)
         end
         locked = locked and held
      end

      -- The row the clock is in sits on a strip of the same background the headings use, and its
      -- words take the heading's colour on it. The lock and the mark at either end keep their own,
      -- since those say something the strip does not.
      local function strip(name)
         return here and highlights.on_strip(name) or name
      end

      local words = here and strip("TimelogHeading") or hl
      local line = {
         { " " .. cell_of(mark, mark_width()) .. "  ", strip(hl) },
         { row.from .. " → " .. row.to .. "  ", here and words or "commentfg" },
         { fit(hm(clock.length(row)), 4), here and words or "commentfg" },
         {
            cell_of(locked and data.marks.protected or data.marks.open, mark_width()) .. "  ",
            strip(passed and hl or (locked and "TimelogRed" or "TimelogTrack")),
         },
      }

      local text = row.what or row.label or "-"
      if here and run_text then
         table.insert(line, { fit(text, math.max(0, width - #run_text)):gsub("%s+$", ""), words })
         table.insert(line, { run_text, strip(run_hl) })
         table.insert(line, { string.rep(" ", math.max(0, width - #run_text - vim.api.nvim_strwidth(text))), words })
      else
         table.insert(line, { fit(text, width), words })
      end

      if here then
         line.fill = "TimelogStrip"
      end

      table.insert(lines, line)

      -- What is meant to be done in this block, from tasks.txt, indented under the row it
      -- belongs to. A task carries no time of its own, so the row it names is when it happens.
      -- The columns of the row above, kept: the time sits under the arrow between the two clock
      -- readings, the duration under the duration, the mark under the padlock and the words under
      -- the words. A block then reads down as one table rather than as a row and a list.
      local mark_cell = mark_width()
      local arrow = 9 + mark_cell
      local span = 18 + mark_cell
      local padlock = 22 + mark_cell

      for _, task in ipairs(waiting[index] or {}) do
         local spent = task.minutes or tasklist.spent(task, data.within)

         -- A thing that happens at a time of day wears a clock, coloured by how close it is. A
         -- thing that happens whenever wears a box. A thing already done wears its tick.
         local moment = tasklist.moment(task, view.date)
         local mark, hl

         if task.stray then
            mark, hl = data.marks.stray, "TimelogRed"
         elseif task.done then
            mark, hl = data.marks.done, "TimelogGreen"
         elseif moment then
            local minutes = tasklist.left(task, view.date, view.date == log.today() and clock.minute_now() or 0)
            mark = data.marks.clock
            hl = (minutes or 0) < 0 and "TimelogRed" or ((minutes or 0) <= 60 and "TimelogYellow" or "TimelogBlue")
         else
            mark, hl = data.marks.todo, priority_hl(task.priority)
         end

         local taken = spent > 0 and hm(spent) or ""

         -- The mark is what a tick from here acts on, so the row carries the line of the task list it
         -- came from. A row the log knows and the task list does not is left alone, and so is any
         -- row of a day other than today, since a tick writes the log with the time now.
         local tick = task.line and view.date == log.today() and function()
            tasklist.toggle_at(task.line)
         end

         table.insert(lines, {
            { string.rep(" ", arrow - 2) },
            { fit(moment or "", 5), task.done and "TimelogTrack" or "commentfg" },
            { string.rep(" ", math.max(0, padlock - arrow - 3)) },
            { cell_of(mark, mark_cell) .. "  ", hl, tick },
            -- The time spent goes to the right edge, where it has the room to be read and cannot
            -- crowd the words of the task.
            {
               fit(task.text, size.inner - padlock - mark_cell - 2 - RULE_INSET - 8),
               task.done and "TimelogTrack" or "normal",
               tick,
            },
            { pad_left(taken, 8), "commentfg" },
         })
      end
   end

   if not standing then
      return lines
   end

   -- The bar takes whatever the line has left once the time remaining has had its place at the right
   -- edge, so it ends where the rules do however long that number happens to be.
   local left = "  " .. hm(standing.left) .. " left"
   local bar = { { "   " } }
   vim.list_extend(bar, meter(standing.share, size.inner - RULE_INSET - 3 - #left, "TimelogPurple"))
   table.insert(bar, { left, "TimelogYellow" })

   table.insert(lines, blank())
   table.insert(lines, bar)

   -- A stamp closes an entry, so the last line says what has finished and everything since it is
   -- time that has not been written down yet.
   local open = data.open
   if open then
      local agrees = stats.matches({ path = open.last }, standing.row.match)
      table.insert(lines, {
         { "   last   ", "commentfg" },
         { fit(open.last, size.inner - RULE_INSET - 10), agrees and "TimelogGreen" or "normal" },
      })

      table.insert(lines, {
         { "   open   ", "commentfg" },
         { hm(open.elapsed) .. " not written down yet", "commentfg" },
      })
   end

   return lines
end

----------------------------------------------------------------------
-- Goals
----------------------------------------------------------------------

local function goal_line(row, capped, width)
   local nearly = data.budget.nearly or 80
   local hl

   if capped then
      hl = row.share > 100 and "TimelogRed" or (row.share >= nearly and "TimelogYellow" or "TimelogGreen")
   else
      hl = row.share >= 100 and "TimelogGreen" or (row.share >= nearly and "TimelogYellow" or "TimelogBlue")
   end

   -- A slot named for weekdays has no target at the weekend, so its row says the day is off rather
   -- than reporting everything logged against it as an overrun.
   if row.resting then
      return {
         { " " .. BULLET .. " ", "TimelogTrack" },
         { fit(row.label, LABEL), "TimelogTrack" },
         { string.rep(RAIL, 12), "TimelogTrack" },
         { " " .. pad_left(hm(row.done), width.done) .. "   ", "TimelogTrack" },
         { "rest", "TimelogTrack" },
      }
   end

   -- The bullet carries the colour of the state, so the left edge of the panel reads as a column of
   -- lights before any of the numbers beside them have been looked at.
   local line = { { " " .. BULLET .. " ", hl }, { fit(row.label, LABEL), "normal" } }
   vim.list_extend(line, meter(row.share, 12, hl))

   local spent = pad_left(hm(row.done), width.done) .. " / " .. fit(hm(row.target), width.target)
   table.insert(line, { " " .. spent, "commentfg" })
   table.insert(line, { string.format("%4d%%", math.min(999, math.floor(row.share))), hl })

   -- The longest unbroken run, which is the other half of what a protected slot asks for.
   if row.stretch then
      local flow = row.flow or 0
      local flow_hl = flow >= 100 and "TimelogGreen" or (flow >= nearly and "TimelogYellow" or "TimelogRed")
      table.insert(line, { "  " .. pad_left(hm(row.longest), 6), flow_hl })
   end

   return line
end

-- Each side of the slash gets the width of the widest value on that side, so the slashes line up
-- down the panel and a month of office work is not cut short.
local function goal_widths()
   local width = { done = 0, target = 0 }

   for _, group in ipairs({ data.protected or {}, data.capped or {} }) do
      for _, row in ipairs(group) do
         width.done = math.max(width.done, vim.api.nvim_strwidth(hm(row.done)))
         width.target = math.max(width.target, vim.api.nvim_strwidth(hm(row.target)))
      end
   end

   return width
end

-- What one goal row needs, and what two of them side by side need with a gap between.
local function goal_column()
   local width = goal_widths()
   return LABEL + width.done + width.target + 31
end

-- The protected slots beside the capped ones where the panel is wide enough for two columns of
-- them, and one under the other where it is not.
local function goals()
   local width = goal_widths()

   local left, right = {}, {}
   for _, row in ipairs(data.protected) do
      table.insert(left, goal_line(row, false, width))
   end
   for _, row in ipairs(data.capped) do
      table.insert(right, goal_line(row, true, width))
   end

   local column = math.floor((size.inner - 3) / 2)
   if column >= goal_column() then
      return widget.grid_col({
         { lines = left, w = column, pad = 3 },
         { lines = right, w = column },
      })
   end

   table.insert(left, blank())
   return vim.list_extend(left, right)
end

----------------------------------------------------------------------
-- A square for every day of the year
----------------------------------------------------------------------

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- A row a month and a column a day of the month. A whole year of the weekday grid needs fifty three
-- columns and does not fit beside another panel, where twelve rows of thirty one do.
local function year_map()
   local year = view.date:sub(1, 4)
   local gap = spacing(31, 4)
   local today = log.today()

   local held = {}
   for _, day in ipairs(stats.days(data.budget_for, data.entries, year .. "-01-01", year .. "-12-31")) do
      held[day.date] = day
   end

   local cell = mark_width() + #gap
   local head = { { string.rep(" ", 4) } }
   for number = 1, 31 do
      local mark = tostring(number)
      mark = number % 5 == 0 and #mark <= cell and pad_left(mark, cell) or string.rep(" ", cell)
      head[#head + 1] = { mark, "TimelogTrack" }
   end

   local lines = { head }

   for month = 1, 12 do
      local line = { { fit(MONTHS[month], 4), "commentfg" } }
      for number = 1, 31 do
         local date = string.format("%s-%02d-%02d", year, month, number)
         local day = held[date]
         if not day or date > today then
            table.insert(line, { string.rep(" ", cell) })
         elseif day.logged and not day.score then
            -- Logged, but under no plan, so there is nothing to have kept or missed.
            table.insert(line, { cell_of(data.marks.unplanned, cell), "TimelogTrack" })
         else
            local level = highlights.level(day.score or 0, day.logged, data.budget)
            table.insert(line, { cell_of(data.marks[level], cell), highlights.LEVELS[level] })
         end
      end
      table.insert(lines, line)
   end

   return lines
end

----------------------------------------------------------------------
-- Every hour of the period, against what the schedule asked for
----------------------------------------------------------------------

-- A cell says how much of that hour went on what the schedule asked for. An hour with nothing in
-- the log stays on the dim step rather than counting as an hour that went wrong.
local function hour_level(cell)
   if not cell or cell.logged == 0 then
      return 1
   end
   local share = cell.agreed / cell.logged
   if share >= 0.9 then
      return 5
   elseif share >= 0.7 then
      return 4
   elseif share >= 0.4 then
      return 3
   end
   return 2
end

local function hour_grid(room)
   local first, last = log.range(data.period_name, view.date)
   local today = log.today()
   local wanted, dates = {}, {}

   -- One row for one day would leave the panel nearly empty, so the day view carries the week up to
   -- today and every row is still a day of its own.
   if data.period_name == "day" then
      first = log.shift(view.date, -6)
   end

   local date = first
   while date <= last and date <= today do
      wanted[date] = true
      table.insert(dates, date)
      date = log.shift(date, 1)
   end

   local grid = stats.hours(data.entries, data.rows_for, wanted)
   local this_hour = tonumber(os.date("%H"))

   -- The hour names are laid into one string at the column they belong to, since a name is two wide
   -- and a column may be narrower than that.
   local gap = spacing(24, 6)
   local cell = mark_width() + #gap
   local label = string.rep(" ", 24 * cell)
   for hour = 0, 23, 3 do
      local at = hour * cell
      label = label:sub(1, at) .. string.format("%02d", hour) .. label:sub(at + 3)
   end

   local lines = { { { string.rep(" ", 5) }, { label, "TimelogTrack" } } }

   -- A day of its own to a row where the panel has the rows for it. A month that does not fit
   -- gathers its days into the week they fall in, and an hour of a week is every copy of that hour
   -- in it.
   local by_week = data.period_name == "month" and #dates + 1 > room

   local groups, order = {}, {}
   for _, day in ipairs(dates) do
      local label
      if by_week then
         label = "w" .. (math.floor((tonumber(day:sub(9, 10)) - 1) / 7) + 1)
      elseif data.period_name == "month" then
         label = day:sub(9, 10) .. " " .. os.date("%a", log.noon(day)):sub(1, 2)
      else
         label = os.date("%a", log.noon(day))
      end

      if not groups[label] then
         groups[label] = { label = label, hours = {} }
         table.insert(order, groups[label])
      end
      groups[label].now = groups[label].now or day == today

      for hour = 0, 23 do
         local cell = grid[day] and grid[day][hour]
         if cell then
            local held = groups[label].hours[hour] or { logged = 0, agreed = 0, loose = 0 }
            held.logged = held.logged + cell.logged
            held.agreed = held.agreed + cell.agreed
            held.loose = held.loose + (cell.loose or 0)
            groups[label].hours[hour] = held
         end
      end
   end

   for _, group in ipairs(order) do
      local line = { { fit(group.label, 6), "commentfg" } }
      -- An hour gets the same mark a day of the year map gets, so a tick means the same thing at
      -- both sizes: the time under it went where the schedule said it would. The hour the clock is
      -- in has not finished yet, so it is drawn as an empty box rather than judged.
      for hour = 0, 23 do
         local held = group.hours[hour]
         if group.now and hour == this_hour then
            table.insert(line, { cell_of(data.marks.now, cell), "TimelogPurple" })
         elseif held and held.logged == 0 and held.loose > 0 then
            -- Something was logged, but no row of the schedule covered that hour.
            table.insert(line, { cell_of(data.marks.unplanned, cell), "TimelogTrack" })
         else
            local level = hour_level(held)
            table.insert(line, { cell_of(data.marks[level], cell), highlights.LEVELS[level] })
         end
      end
      table.insert(lines, line)
   end

   return lines
end

----------------------------------------------------------------------
-- The header
----------------------------------------------------------------------

local render

local function set_period(period)
   view.period = period
   render()
end

M.set_period = set_period

-- One period back or forward, in whatever unit the tab is showing. The window never opens on a day
-- that has not happened yet, so stepping forward stops at today.
local function step(by)
   local date = view.date

   if view.period == "month" then
      local year, month = tonumber(date:sub(1, 4)), tonumber(date:sub(6, 7))
      date = os.date("%Y-%m-01", os.time({ year = year, month = month + by, day = 1, hour = 12 }))
   else
      date = log.shift(date, by * (view.period == "week" and 7 or 1))
   end

   view.date = date
   render()
end

M.step = step

function M.today()
   view.date = log.today()
   render()
end

local function header()
   local first, last = log.range(data.period_name, view.date)
   local span = first == last and first or first .. " to " .. last

   local title = { { " TIMELOG ", "TimelogHeading" } }

   for _, period in ipairs(PERIODS) do
      local active = view.period == period
      table.insert(title, { "  " })
      table.insert(title, {
         " " .. period .. " (" .. period:sub(1, 1) .. ") ",
         active and "TimelogTabOn" or "TimelogTab",
         {
            click = function()
               set_period(period)
            end,
         },
      })
   end

   table.insert(title, { "   " .. span, "commentfg" })
   table.insert(title, { "_pad_" })

   -- The keys are only worth showing where they fit. A narrow window keeps the tabs and the dates,
   -- which say something, over a reminder of keys that are one press away from being remembered.
   local so_far = 0
   for _, chunk in ipairs(title) do
      if chunk[1] ~= "_pad_" then
         so_far = so_far + vim.api.nvim_strwidth(chunk[1])
      end
   end

   for _, hint in ipairs({ "t tasks   l log   |   p prev   n next   . today   r reload   q close", "t l | p n . r q" }) do
      if so_far + #hint + 2 <= size.width - RULE_INSET then
         table.insert(title, { hint, "TimelogTrack" })
         break
      end
   end

   return {
      widget.hpad(title, size.width - RULE_INSET),
      widget.separator("─", size.width - RULE_INSET, "TimelogFrame"),
      blank(),
   }
end

----------------------------------------------------------------------
-- Reading everything in, then drawing it
----------------------------------------------------------------------

local function gather()
   local function budget_for(date)
      return config.budget(date)
   end

   -- The day is drawn from midnight to midnight, so a block that runs over midnight is drawn as its
   -- two halves, the tail of last night at the top and the start of tonight at the bottom. Both
   -- carry the group and the label of the block they came from, so it is still one slot to score.
   local function rows_for(date)
      local rows = {}

      for _, row in ipairs(stats.schedule_for(config.schedule(date), date)) do
         local from, to = clock.minute_of_day(row.from), clock.minute_of_day(row.to)

         if to < from then
            table.insert(rows, vim.tbl_extend("force", row, { to = "24:00" }))
            table.insert(rows, vim.tbl_extend("force", row, { from = "00:00" }))
         else
            table.insert(rows, row)
         end
      end

      table.sort(rows, function(one, other)
         return clock.minute_of_day(one.from) < clock.minute_of_day(other.from)
      end)

      return rows
   end

   local budget = config.budget(view.date)
   local period = view.period == "day" and "day" or view.period
   local first, last = log.range(period, view.date)
   local entries = log.entries(config.timelog())
   local within = stats.between(entries, first, last)

   local dates = {}
   local date = first
   while date <= last do
      table.insert(dates, date)
      date = log.shift(date, 1)
   end

   data = {
      budget = budget,
      marks = highlights.marks(budget),
      schedule = rows_for(view.date),
      rows_for = rows_for,
      budget_for = budget_for,
      tasks = config.tasks(view.date),
      period_name = period,
      entries = entries,
      within = within,
      open = log.open(config.timelog()),
      tasklist = tasklist.settle(tasklist.all(), entries, view.date),
      protected = stats.goals(budget_for, within, dates, budget.tolerance, "protected"),
      capped = stats.goals(budget_for, within, dates, budget.tolerance, "capped"),
   }
end

-- The panels share the window between them, so their size comes from the window rather than from a
-- number written here. The three columns between the two halves are the rule and a space each side.
-- The panels stack down one column, so each of them gets the whole width of the window and the
-- window itself is half the screen with the log beside it.
local function measure()
   size.width = vim.api.nvim_win_get_width(view.win) - XPAD * 2
   size.inner = size.width
end

-- A row of air between the panels. The rule that separates them is drawn under each heading rather
-- than between them, so a heading and the line under it read as one thing.
local function rule()
   return { blank() }
end

local function layout()
   local now_lines = timetable()
   local goal_lines = goals()
   local hour_lines = hour_grid(HOUR_ROWS)
   local year_lines = year_map()

   return {
      { name = "header", lines = header },
      {
         name = "now",
         lines = function()
            return panel("now", now_lines, #now_lines + 2)
         end,
      },
      { name = "rule1", lines = rule },
      {
         name = "goals",
         lines = function()
            return panel(view.period .. " goals", goal_lines, #goal_lines + 2)
         end,
      },
      { name = "rule2", lines = rule },
      {
         name = "hours",
         lines = function()
            return panel(view.period .. " by the hour", hour_lines, #hour_lines + 2)
         end,
      },
      { name = "rule3", lines = rule },
      {
         name = "year",
         lines = function()
            return panel(view.date:sub(1, 4), year_lines, #year_lines + 2)
         end,
      },
      {
         -- One key for the page. The marks say the same thing in both grids, so it is written once
         -- at the foot rather than over each of them.
         name = "tail",
         lines = function()
            local line = { { "_pad_" } }
            vim.list_extend(line, legend())
            return { blank(), widget.hpad(line, size.inner - RULE_INSET) }
         end,
      },
   }
end

render = function()
   local buf = view.buf
   if not buf or not vim.api.nvim_buf_is_valid(buf) then
      return
   end
   if not view.win or not vim.api.nvim_win_is_valid(view.win) then
      return
   end

   highlights.setup()
   gather()
   measure()

   vim.bo[buf].modifiable = true
   vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)

   volt.gen_data({ { buf = buf, layout = layout(), xpad = XPAD, ns = namespace } })

   local height = require("volt.state")[buf].h
   volt.run(buf, { h = height, w = size.width + XPAD })
end

M.render = render

-- Tick the task the cursor is on. A row that can be ticked carries the action volt records for the
-- mouse, so the keyboard runs the same one and the column the cursor sits in does not matter.
function M.tick()
   local held = require("volt.state")[view.buf]
   local row = vim.api.nvim_win_get_cursor(0)[1]

   for _, item in ipairs(held and held.clickables[row] or {}) do
      if type(item.actions) == "function" then
         item.actions()
         return
      end
   end
end

function M.attach(buf, win)
   view.buf = buf
   view.win = win
   view.date = log.today()
   view.period = "day"
   render()
end

return M
