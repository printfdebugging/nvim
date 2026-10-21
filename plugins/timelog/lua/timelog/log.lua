----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Reading log.txt. A line is a stamp, a colon and a space, then the entry:
--
--     2026-09-13 19:11 +0530: office: cool: 1234: fix the crash
--
-- The time is the moment the entry ended, so an entry runs from the line above it and is dated by
-- the day that line fell on. The first line of the file measures nothing. An entry holding two
-- asterisks is slacking and one holding three is left out altogether.
--
-- The first piece of an entry is its category, which is a key of tasks.lua. What follows is the
-- chain of tasks under it, with any free text of the entry on the end.

local M = {}

local STAMP = "^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d) ([+-])(%d%d)(%d%d): (.*)$"

-- Days since 1970-01-01 for a date in the proleptic Gregorian calendar, which gives a timestamp
-- that does not depend on the time zone this runs in.
local function days_from_civil(year, month, day)
   year = month <= 2 and year - 1 or year
   local era = math.floor(year / 400)
   local year_of_era = year - era * 400
   local day_of_year = math.floor((153 * (month + (month > 2 and -3 or 9)) + 2) / 5) + day - 1
   local day_of_era = year_of_era * 365 + math.floor(year_of_era / 4) - math.floor(year_of_era / 100) + day_of_year
   return era * 146097 + day_of_era - 719468
end

-- Noon on a date, as a Lua timestamp. Noon keeps a day of arithmetic clear of daylight saving.
function M.noon(date)
   local year, month, day = date:match("(%d+)-(%d+)-(%d+)")
   return os.time({ year = tonumber(year), month = tonumber(month), day = tonumber(day), hour = 12 })
end

function M.today()
   return os.date("%Y-%m-%d")
end

function M.shift(date, days)
   return os.date("%Y-%m-%d", M.noon(date) + days * 86400)
end

-- The first and the last day of the period holding a date. The period is day, week or month.
function M.range(period, date)
   local moment = M.noon(date)

   if period == "week" then
      local weekday = tonumber(os.date("%u", moment))
      return M.shift(date, 1 - weekday), M.shift(date, 7 - weekday)
   end

   if period == "month" then
      local year, month = tonumber(os.date("%Y", moment)), tonumber(os.date("%m", moment))
      local next_month = os.time({ year = year, month = month + 1, day = 1, hour = 12 })
      return os.date("%Y-%m-01", moment), os.date("%Y-%m-%d", next_month - 86400)
   end

   return date, date
end

function M.days_in(first, last)
   return math.floor((M.noon(last) - M.noon(first)) / 86400) + 1
end

-- Every entry of the log, oldest first.
function M.entries(path)
   local found = {}
   if not path or vim.fn.filereadable(path) == 0 then
      return found
   end

   local previous
   for number, line in ipairs(vim.fn.readfile(path)) do
      local year, month, day, hour, minute, sign, offset_hour, offset_minute, text = line:match(STAMP)

      if year then
         local stamp = days_from_civil(tonumber(year), tonumber(month), tonumber(day)) * 1440 + tonumber(hour) * 60 + tonumber(minute) - (sign == "-" and -1 or 1) * (tonumber(offset_hour) * 60 + tonumber(offset_minute))

         text = vim.trim(text)

         if previous and not text:find("%*%*%*") then
            local spent = stamp - previous.stamp
            if spent > 0 then
               local parts = vim.split(text, ": ", { plain = true })
               table.insert(found, {
                  line = number,
                  date = previous.date,
                  start = previous.wall,
                  minutes = spent,
                  slack = text:find("%*%*") ~= nil,
                  category = parts[1],
                  task = table.concat(parts, ": ", 1, math.min(2, #parts)),
                  path = text,
               })
            end
         end

         previous = {
            stamp = stamp,
            wall = tonumber(hour) * 60 + tonumber(minute),
            date = year .. "-" .. month .. "-" .. day,
         }
      end
   end

   return found
end

-- The last line of the log, and how long ago it was written. A stamp is the moment an entry ended,
-- so the text of that line is what has just finished rather than what is happening now, and the
-- minutes since it are time that carries no entry at all.
function M.open(path)
   if not path or vim.fn.filereadable(path) == 0 then
      return nil
   end

   local lines = vim.fn.readfile(path)

   for i = #lines, 1, -1 do
      local year, month, day, hour, minute, _, _, _, text = lines[i]:match(STAMP)
      if year then
         local date = year .. "-" .. month .. "-" .. day
         local wall = tonumber(hour) * 60 + tonumber(minute)
         local now = os.date("*t")
         local elapsed = math.floor((os.time() - M.noon(date)) / 86400 + 0.5) * 1440 + now.hour * 60 + now.min - wall

         return {
            ended = string.format("%s:%s", hour, minute),
            date = date,
            last = vim.trim(text),
            elapsed = math.max(0, elapsed),
         }
      end
   end

   return nil
end

return M
