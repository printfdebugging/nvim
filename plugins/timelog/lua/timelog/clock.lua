----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Where the clock stands in the daily schedule.

local M = {}

local function minute_of_day(reading)
   local hour, minute = reading:match("(%d+):(%d+)")
   return tonumber(hour) * 60 + tonumber(minute)
end

-- A row that ends earlier than it starts runs past midnight, so its length is what is left of the
-- day plus what has already passed of the next one.
local function length(row)
   local from, to = minute_of_day(row.from), minute_of_day(row.to)
   return to > from and to - from or 1440 - from + to
end

M.length = length

-- The minute of the day the clock stands at now.
function M.minute_now()
   return minute_of_day(os.date("%H:%M"))
end

function M.minute_of_day(reading)
   return minute_of_day(reading)
end

local function holds(row, now)
   local from = minute_of_day(row.from)
   local passed = (now - from) % 1440
   return passed < length(row), passed
end

-- Whether a row covers a minute of the day. What the schedule is checked for consistency with.
function M.holds(row, minute)
   return (holds(row, minute))
end

-- The row the clock is in, the one after it, and how far through the first one the day has come.
function M.now(schedule, now)
   now = now or minute_of_day(os.date("%H:%M"))

   for i, row in ipairs(schedule) do
      local inside, passed = holds(row, now)
      if inside then
         local span = length(row)
         return {
            index = i,
            row = row,
            next_row = schedule[i % #schedule + 1],
            passed = passed,
            left = span - passed,
            share = passed / span * 100,
         }
      end
   end
   return nil
end

return M
