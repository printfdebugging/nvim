----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Sending a period of entries to the server named in config.lua.

local config = require("timelog.config")
local log = require("timelog.log")
local stats = require("timelog.stats")

local M = {}

----------------------------------------------------------------------
-- Submitting
----------------------------------------------------------------------

-- The category that is sent, and the days of the period that carry anything of it. The server
-- replaces whatever it already holds for a day it is sent, so a day always goes up whole.
local function payload(period, date)
   local server = config.server(date or log.today())
   local category, entry

   for name, held in pairs(server) do
      if held.submit then
         category, entry = name, held
      end
   end

   if not category then
      vim.notify("timelog: no entry of the server table in config.lua is marked submit", vim.log.levels.ERROR)
      return nil
   end

   local first, last = log.range(period or "day", date or log.today())
   local entries = stats.between(log.entries(config.timelog()), first, last)
   local days = {}

   -- The body is written in config.lua, given the day's entries and the category, so the shape the
   -- other end wants is settled there rather than here.
   if type(entry.body) ~= "function" then
      vim.notify(("timelog: %s has no body function in config.lua"):format(category), vim.log.levels.ERROR)
      return nil
   end

   local shape = entry.body

   local day = first
   while day <= last do
      local body = shape(stats.between(entries, day, day), category, day)
      if body then
         table.insert(days, { day = day, body = body })
      end
      day = log.shift(day, 1)
   end

   return { category = category, entry = entry, days = days, entries = entries, first = first, last = last }
end

-- What would be sent, written out exactly as the server would receive it.
local function lines_of(held)
   local lines = {
      { ("%s, %s to %s"):format(held.category, held.first, held.last), "Title" },
   }

   for _, field in ipairs(held.days) do
      table.insert(lines, { "\n" .. field.day .. "\n", "Directory" })
      table.insert(lines, { field.body })
   end

   if #held.days == 0 then
      table.insert(lines, { "\nnothing to submit\n", "WarningMsg" })
   end

   return lines
end

function M.report(period, date)
   local held = payload(period, date)
   if held then
      vim.api.nvim_echo(lines_of(held), true, {})
   end
end

-- The days of a period, each sent whole, once they have been looked at.
function M.submit(period, date)
   local held = payload(period, date)
   if not held then
      return
   end

   if type(held.entry.send) ~= "function" then
      vim.notify("timelog: no send function for " .. held.category, vim.log.levels.ERROR)
      return
   end

   if #held.days == 0 then
      vim.notify(("timelog: nothing to submit between %s and %s"):format(held.first, held.last), vim.log.levels.WARN)
      return
   end

   -- The payload is not printed here. A month of it runs past a screenful, and the press-ENTER
   -- prompt that follows would answer the question below before it has been read. :Report prints
   -- the whole of it.
   local days = #held.days
   local asked = ("Send %d day%s of %s, %s to %s?"):format(days, days == 1 and "" or "s", held.category, held.days[1].day, held.days[days].day)

   local answer = vim.fn.confirm(asked, "&Send\n&Cancel", 2)

   -- The dialog leaves its own lines on the command line, and anything written under them brings
   -- up the prompt asking for a key. Drawing the screen again clears them first.
   vim.cmd("redraw")

   if answer ~= 1 then
      vim.notify("timelog: not sent")
      return
   end

   -- The sending is the config's own, so nothing here knows the transport. It answers true when it
   -- has gone, or false and a line saying why.
   local ok, problem = held.entry.send(held)

   if ok then
      vim.notify(("timelog: sent %d day%s of %s"):format(days, days == 1 and "" or "s", held.category))
   else
      vim.notify("timelog: not sent. " .. (problem or "the send function gave nothing"), vim.log.levels.ERROR)
   end
end

return M
