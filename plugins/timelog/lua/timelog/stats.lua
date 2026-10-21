----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Adding the log up against the budget.

local log = require("timelog.log")

local M = {}

-- Whether a row of the schedule says what counts as keeping it. A row with no match list asks for
-- nothing in particular, so the time under it is left unjudged rather than counted as time that
-- went wrong.
local function judges(row)
   return row and row.match and #row.match > 0
end

-- An entry counts towards a slot when one of the slot's match strings is the whole of the entry or
-- the head of it up to a colon, so "office" catches "office: cool: 1234: fix the crash".
function M.matches(entry, match)
   for _, prefix in ipairs(match or {}) do
      if entry.path == prefix or entry.path:sub(1, #prefix + 2) == prefix .. ": " then
         return true
      end
   end
   return false
end

function M.between(entries, first, last)
   local within = {}
   for _, entry in ipairs(entries) do
      if entry.date >= first and entry.date <= last then
         table.insert(within, entry)
      end
   end
   return within
end

function M.spent(entries, match)
   local minutes = 0
   for _, entry in ipairs(entries) do
      if M.matches(entry, match) then
         minutes = minutes + entry.minutes
      end
   end
   return minutes
end

-- The unbroken stretches a slot was worked in, in the order they happened. An entry that matches
-- nothing breaks the run, unless it is shorter than the tolerance, which lets a few minutes away
-- from the desk pass without counting as an interruption.
function M.stretches(entries, match, tolerance)
   tolerance = tolerance or 0

   local runs, current, waiting = {}, 0, 0

   for _, entry in ipairs(entries) do
      if M.matches(entry, match) then
         current = current + waiting + entry.minutes
         waiting = 0
      elseif current > 0 and entry.minutes <= tolerance then
         waiting = waiting + entry.minutes
      else
         if current > 0 then
            table.insert(runs, current)
         end
         current, waiting = 0, 0
      end
   end

   if current > 0 then
      table.insert(runs, current)
   end

   return runs
end

-- The days of the week a slot is named for. A slot with no days field counts on all of them.
local WEEKDAY = { sun = 0, mon = 1, tue = 2, wed = 3, thu = 4, fri = 5, sat = 6 }
local GROUPS = {
   weekdays = { "mon", "tue", "wed", "thu", "fri" },
   weekends = { "sat", "sun" },
   everyday = { "sun", "mon", "tue", "wed", "thu", "fri", "sat" },
}

-- Whether a slot or a schedule row counts on a date. Days names the days of the week it holds for,
-- and since and till bound it in time, so a target added when responsibilities changed does not
-- reach back over the months before it existed.
function M.applies(slot, date)
   -- Since and till may name a time of day as well as a day. The day itself still counts; the hours
   -- of it before the plan began are held back further down, where the minutes are known.
   if slot.since and date < slot.since:sub(1, 10) then
      return false
   end
   if slot.till and date > slot.till:sub(1, 10) then
      return false
   end

   local named = slot.days
   if not named then
      return true
   end

   named = type(named) == "string" and (GROUPS[named] or { named }) or named
   local weekday = tonumber(os.date("%w", log.noon(date)))

   for _, name in ipairs(named) do
      if WEEKDAY[tostring(name):lower()] == weekday then
         return true
      end
   end
   return false
end

-- The rows of the schedule that apply to one date. A row with no days field applies to every day.
-- Since and till bound it in time, so a day before the shape of the day was written is left with no
-- rows at all and reads as unmeasured rather than as a day that went wrong.
function M.schedule_for(schedule, date)
   local rows = {}

   for _, row in ipairs(schedule or {}) do
      if M.applies(row, date) then
         table.insert(rows, row)
      end
   end

   return rows
end

-- The unbroken run the last entry of the log is part of, and nothing where the last entry belongs
-- to something else. That is the block being built right now, which is the one worth knowing the
-- length of before deciding whether to break off.
function M.trailing(entries, match, tolerance)
   if #entries == 0 or not M.matches(entries[#entries], match) then
      return 0
   end

   local runs = M.stretches(entries, match, tolerance)
   return runs[#runs] or 0
end

-- The day groups a varying target may be keyed by, most particular first, so a Saturday named on its
-- own beats the weekend it belongs to.
local BY_DAY = { "sun", "mon", "tue", "wed", "thu", "fri", "sat", "weekends", "weekdays", "everyday" }

-- The hours a slot asks of one date. A number asks the same of every day. A table asks whatever the
-- day group naming that date says, and its first value where none does:
--
--     hours = { 4, weekends = 8 }
local function hours_on(slot, date)
   if type(slot.hours) ~= "table" then
      return slot.hours or 0
   end

   for _, name in ipairs(BY_DAY) do
      if slot.hours[name] and M.applies({ days = name }, date) then
         return slot.hours[name]
      end
   end

   return slot.hours[1] or 0
end

-- Whether a slot asks for anything at all on any day, which tells a day it is resting on apart from
-- one it simply asks nothing of.
local function asks_anything(slot)
   if type(slot.hours) ~= "table" then
      return (slot.hours or 0) > 0
   end

   for _, value in pairs(slot.hours) do
      if value > 0 then
         return true
      end
   end
   return false
end

M.asks_anything = asks_anything

-- A target written per day, week or month, measured over a window of days. A daily target counts
-- each day the slot is named for at whatever that day asks, so eight hours a day on weekdays is
-- forty hours in a week rather than fifty six.
function M.target(slot, dates)
   if (slot.per or "day") == "day" then
      local total = 0
      for _, date in ipairs(dates) do
         if M.applies(slot, date) then
            total = total + hours_on(slot, date) * 60
         end
      end
      return total
   end

   local counted = 0
   for _, date in ipairs(dates) do
      if M.applies(slot, date) then
         counted = counted + 1
      end
   end

   local per = { week = 7, month = 30 }
   return hours_on(slot, dates[1] or "") * 60 * counted / per[slot.per]
end

-- One row per slot of the period, carrying what was spent, what was asked for, and how broken up
-- the time was. Budget_for is asked for the budget of each day, so a period crossing a change of
-- plan asks each of its days for what that day's plan wanted and adds the answers together.
function M.goals(budget_for, entries, dates, tolerance, which)
   local order, held = {}, {}

   for _, date in ipairs(dates) do
      for _, slot in ipairs(budget_for(date)[which] or {}) do
         if M.applies(slot, date) then
            local key = slot.label or which

            if not held[key] then
               held[key] = {
                  label = slot.label,
                  match = slot.match,
                  group = slot.group,
                  target = 0,
                  asks = false,
                  on = {},
               }
               table.insert(order, key)
            end

            local row = held[key]
            row.target = row.target + M.target(slot, { date })
            row.stretch = slot.stretch and slot.stretch * 60 or row.stretch
            row.asks = row.asks or asks_anything(slot)
            row.on[date] = true
         end
      end
   end

   local rows = {}

   for _, key in ipairs(order) do
      local row = held[key]

      local counted = {}
      for _, entry in ipairs(entries) do
         if row.on[entry.date] then
            table.insert(counted, entry)
         end
      end

      local done = M.spent(counted, row.match)
      local runs = M.stretches(counted, row.match, tolerance)

      local longest = 0
      for _, run in ipairs(runs) do
         longest = math.max(longest, run)
      end

      table.insert(rows, {
         label = row.label,
         match = row.match,
         group = row.group,
         resting = row.target == 0 and row.asks,
         done = done,
         target = row.target,
         share = row.target > 0 and done / row.target * 100 or (done > 0 and 200 or 0),
         blocks = #runs,
         runs = runs,
         longest = longest,
         stretch = row.stretch,
         flow = row.stretch and math.min(100, longest / row.stretch * 100) or nil,
      })
   end

   return rows
end

-- The entries of each day, keyed by the day they belong to. Scoring half a year one day at a time
-- walks the whole log for every day otherwise.
function M.by_date(entries)
   local days = {}
   for _, entry in ipairs(entries) do
      local held = days[entry.date]
      if held then
         table.insert(held, entry)
      else
         days[entry.date] = { entry }
      end
   end
   return days
end

-- How a single day went, out of a hundred. Two parts go into it. The time part is the protected
-- time that was reached. The flow part is how much of the longest unbroken stretch each protected
-- slot asked for was actually worked in one go, so eight hours taken in eight pieces scores well
-- below eight hours taken in two. Capped time taken past its cap comes off the total.
function M.score(budget, day, date)
   day = day or {}

   -- A day no plan covers is not a day that went well. It is not judged at all, and the map says
   -- so rather than crediting it with everything it was never asked for.
   if #(budget.protected or {}) == 0 and #(budget.capped or {}) == 0 then
      return nil
   end

   local weight = budget.weight or {}
   local time_weight = (weight.time or 70) / 100
   local flow_weight = (weight.flow or 30) / 100

   local reached, asked = 0, 0
   local held, wanted = 0, 0
   local overrun = 0

   local dates = { date }

   for _, slot in ipairs(budget.protected or {}) do
      local target = M.target(slot, dates)
      asked = asked + target
      reached = reached + math.min(M.spent(day, slot.match), target)

      if slot.stretch and target > 0 then
         local longest = 0
         for _, run in ipairs(M.stretches(day, slot.match, budget.tolerance)) do
            longest = math.max(longest, run)
         end
         wanted = wanted + slot.stretch * 60
         held = held + math.min(longest, slot.stretch * 60)
      end
   end

   local allowed = 0
   for _, slot in ipairs(budget.capped or {}) do
      local cap = M.target(slot, dates)
      allowed = allowed + cap
      overrun = overrun + math.max(0, M.spent(day, slot.match) - cap)
   end

   -- A day the budget asks nothing of is a rest day. It starts whole and only what was taken past
   -- a cap comes off it.
   if asked == 0 then
      return math.max(0, 100 - (allowed > 0 and overrun / allowed * 100 or 0))
   end

   local time = reached / asked
   local flow = wanted > 0 and held / wanted or time
   local penalty = overrun / asked

   return math.max(0, math.min(100, (time * time_weight + flow * flow_weight - penalty) * 100))
end

-- One row per day between two dates, oldest first, each carrying the score of that day and whether
-- anything was logged on it at all.
-- Budget_for is asked for the budget of one date, so a year crossing a change of plan is scored by
-- the rules that were in force on each of its days.
function M.days(budget_for, entries, first, last)
   local held = M.by_date(entries)
   local series = {}
   local date = first

   while date <= last do
      local day = held[date]
      table.insert(series, {
         date = date,
         logged = day ~= nil,
         score = day and M.score(budget_for(date), day, date) or nil,
      })
      date = log.shift(date, 1)
   end

   return series
end

-- Minutes of every hour of every day, and how many of them agreed with what the schedule asked for
-- at that hour. An entry is sliced at each hour boundary and at midnight, so an entry that runs
-- from half past nine to half past eleven puts thirty minutes in one hour and sixty in the next.
-- Rows_for is asked for the rows of one date, because the shape of a day changes with the day and
-- with the plan that was in force on it.
function M.hours(entries, rows_for, wanted)
   local clock = require("timelog.clock")

   local plan = {}
   local function plan_for(date)
      if not plan[date] then
         local rows = rows_for(date)
         plan[date] = {}
         for hour = 0, 23 do
            local standing = clock.now(rows, hour * 60 + 30)
            plan[date][hour] = standing and standing.row or nil
         end
      end
      return plan[date]
   end

   local grid = {}
   local function bucket(date, hour)
      if not wanted[date] then
         return nil
      end
      grid[date] = grid[date] or {}
      grid[date][hour] = grid[date][hour] or { logged = 0, agreed = 0, loose = 0 }
      return grid[date][hour]
   end

   for _, entry in ipairs(entries) do
      local at = entry.start or 0
      local left = entry.minutes
      local date = entry.date

      while left > 0 do
         local hour = math.floor(at / 60) % 24
         local take = math.min(60 - at % 60, left)
         local cell = bucket(date, hour)

         -- Minutes under a row that says nothing, or under no row at all, are kept apart. They are
         -- neither on plan nor off it: there was no plan covering them.
         local row = cell and plan_for(date)[hour]
         if row and row.since_at and at % 1440 < row.since_at then
            row = nil
         end

         if cell and judges(row) then
            cell.logged = cell.logged + take
            if M.matches(entry, row.match) then
               cell.agreed = cell.agreed + take
            end
         elseif cell then
            cell.loose = cell.loose + take
         end

         at = at + take
         left = left - take
         if at >= 1440 then
            at = at - 1440
            date = log.shift(date, 1)
         end
      end
   end

   return grid
end

-- How each row of the schedule actually went on one day: the minutes that carry an entry the row
-- judges, and how many of those went on what it asked for. Worked a minute at a time, so a row that
-- does not open on the hour is still measured exactly.
function M.plan(entries, rows_for, date)
   local clock = require("timelog.clock")

   local rows = rows_for(date)

   local owner = {}
   for minute = 0, 1439 do
      local standing = clock.now(rows, minute)
      owner[minute] = standing and standing.index or nil
   end

   local tally = {}

   for _, entry in ipairs(M.between(entries, log.shift(date, -1), date)) do
      local at = entry.start or 0
      local left = entry.minutes
      local day = entry.date

      while left > 0 do
         local index = day == date and owner[at] or nil

         local row = index and rows[index]
         if row and row.since_at and at < row.since_at then
            row = nil
         end

         if row and judges(row) then
            local cell = tally[index] or { logged = 0, agreed = 0 }
            cell.logged = cell.logged + 1
            if M.matches(entry, row.match) then
               cell.agreed = cell.agreed + 1
            end
            tally[index] = cell
         end

         at = at + 1
         left = left - 1
         if at >= 1440 then
            at = 0
            day = log.shift(day, 1)
         end
      end
   end

   return tally
end

-- The chain of tasks.lua an entry was filed under, which is what the time should be counted
-- against. The longest one wins, so "office: cool: tiles" beats "office: cool". A category with
-- nothing listed under it is a task in its own right, and everything after it is the free text of
-- the entry rather than a chain to split on.
local function filed_under(entry, tasks)
   local listed = tasks and tasks[entry.category]
   local under = entry.category

   for category, under_it in pairs(tasks or {}) do
      for _, task in ipairs(under_it) do
         local chain = category .. ": " .. task
         if #chain > #under and M.matches(entry, { chain }) then
            under = chain
         end
      end
   end

   -- A category that lists tasks but none of them fits this entry still says more than its own
   -- name, so the piece after it is kept. A category that lists nothing does not.
   if under == entry.category and listed and #listed > 0 then
      return entry.task
   end

   return under
end

-- Minutes against the chain each entry was filed under, longest first. That keeps the free text of
-- an entry out of the key while still telling the parts of the office day apart.
function M.by_task(entries, tasks)
   local total = {}
   for _, entry in ipairs(entries) do
      local key = filed_under(entry, tasks)
      total[key] = (total[key] or 0) + entry.minutes
   end

   local rows = {}
   for task, minutes in pairs(total) do
      table.insert(rows, { task = task, minutes = minutes })
   end
   table.sort(rows, function(one, other)
      return one.minutes > other.minutes
   end)
   return rows
end

return M
