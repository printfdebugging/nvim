----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- :checkhealth timelog. Everything here is a mistake the plugin can make silently: a schedule that
-- leaves an hour to two rows or to none, a name that is spelled one way in one table and another
-- way somewhere else, and a match that catches nothing in the log it is meant to measure.

local clock = require("timelog.clock")
local config = require("timelog.config")
local log = require("timelog.log")
local stats = require("timelog.stats")

local M = {}

local DAYS = { "mon", "tue", "wed", "thu", "fri", "sat", "sun" }

local function clock_of(minute)
   return ("%02d:%02d"):format(math.floor(minute / 60), minute % 60)
end

-- A sorted list of minutes written as the spans it forms, so a report names 11:00 to 19:00 rather
-- than four hundred and eighty numbers.
local function spans(minutes)
   local out, first, last = {}, nil, nil

   for _, minute in ipairs(minutes) do
      if last and minute == last + 1 then
         last = minute
      else
         if first then
            table.insert(out, clock_of(first) .. " to " .. clock_of(last + 1))
         end
         first, last = minute, minute
      end
   end

   if first then
      table.insert(out, clock_of(first) .. " to " .. clock_of(last + 1))
   end
   return table.concat(out, ", ")
end

local function names_of(row)
   local named = row.group
   named = type(named) == "string" and { named } or named or {}
   return named
end

-- A date in the week in hand, so each weekday can be asked about without waiting for it to come
-- round, and so a row that only starts from some date is judged as it will actually be used.
local function day_named(name)
   local today = log.today()
   local weekday = tonumber(os.date("%u", log.noon(today)))
   local at = { mon = 1, tue = 2, wed = 3, thu = 4, fri = 5, sat = 6, sun = 7 }
   return log.shift(today, at[name] - weekday)
end

----------------------------------------------------------------------
-- The checks
----------------------------------------------------------------------

-- Every minute of every weekday should be claimed by exactly one row. Two rows claiming a minute is
-- the worse of the two, because the second one never fires and nothing says so.
local function check_schedule(schedule)
   for _, name in ipairs(DAYS) do
      local rows = stats.schedule_for(schedule, day_named(name))
      local empty, twice, blamed = {}, {}, {}

      for minute = 0, 1439 do
         local holding = {}
         for index, row in ipairs(rows) do
            if clock.holds(row, minute) then
               table.insert(holding, index)
            end
         end

         if #holding == 0 then
            table.insert(empty, minute)
         elseif #holding > 1 then
            table.insert(twice, minute)
            for _, index in ipairs(holding) do
               blamed[rows[index].from .. " to " .. rows[index].to] = true
            end
         end
      end

      if #twice > 0 then
         local rows_named = vim.tbl_keys(blamed)
         table.sort(rows_named)
         vim.health.error(
            ("%s: %s claimed by more than one row (%s). Only the first of them is ever used."):format(name, spans(twice), table.concat(rows_named, ", ")),
            { "Give the rows a days field so that only one of them applies to this day." }
         )
      end

      if #empty > 0 then
         vim.health.warn(("%s: %s claimed by no row, so nothing logged then is judged."):format(name, spans(empty)))
      end
   end
end

-- A name written in the budget or the schedule that the groups table does not hold. The row is left
-- matching nothing at all, which looks like an activity nobody ever does.
local function check_names(groups, budget, schedule)
   local missing = {}

   local function look(named, where)
      for _, name in ipairs(named) do
         if not groups[name] then
            table.insert(missing, name .. ", named in " .. where)
         end
      end
   end

   for _, slot in ipairs(budget.protected or {}) do
      look(names_of(slot), "a protected slot")
   end
   for _, slot in ipairs(budget.capped or {}) do
      look(names_of(slot), "a capped slot")
   end
   for _, row in ipairs(schedule) do
      look(names_of(row), "the " .. row.from .. " row of the schedule")
   end

   if #missing == 0 then
      vim.health.ok("every group named is defined")
      return
   end

   for _, name in ipairs(missing) do
      vim.health.error("no such group: " .. name)
   end
end

-- The days a group counts on, said in the budget and said again in the schedule. Saying it in only
-- one of them is what leaves a goal reading rest while the timetable still asks for the work.
local function check_days(budget, schedule)
   local told = {}

   for _, group in ipairs({ budget.protected or {}, budget.capped or {} }) do
      for _, slot in ipairs(group) do
         for _, name in ipairs(names_of(slot)) do
            told[name] = told[name] or slot.days
         end
      end
   end

   local quiet = true

   for _, row in ipairs(schedule) do
      for _, name in ipairs(names_of(row)) do
         if told[name] and not row.days and #names_of(row) == 1 then
            quiet = false
            vim.health.warn(("%s asks for %s on %s only, but the %s row of the schedule asks for it every day."):format(name, name, tostring(told[name]), row.from), { ('Add days = "' .. tostring(told[name]) .. '" to that row.') })
         end
      end
   end

   if quiet then
      vim.health.ok("the budget and the schedule agree about which days things happen on")
   end
end

-- A match that catches nothing in the log. Every silent panel of zeroes so far has been one of
-- these: a prefix naming a task without the category above it, or a category renamed in one place.
local function check_matches(groups, entries)
   if #entries == 0 then
      vim.health.warn("the log holds no entries yet, so the matches cannot be checked against it")
      return
   end

   local dead = {}

   for name, group in pairs(groups) do
      for _, prefix in ipairs(group.match or {}) do
         local found = false
         for _, entry in ipairs(entries) do
            found = found or stats.matches(entry, { prefix })
         end
         if not found then
            table.insert(dead, ("%s matches %q, which nothing in the log begins with"):format(name, prefix))
         end
      end
   end

   table.sort(dead)

   if #dead == 0 then
      vim.health.ok("every match catches something in the log")
      return
   end

   for _, line in ipairs(dead) do
      vim.health.warn(line, { "A match has to be a whole piece of an entry: chores: bath, not bath." })
   end
end

-- The other direction, and the worse of the two. An entry that no group matches is time the log
-- holds and every goal is blind to: it counts towards nothing, and it shows as off plan in every
-- hour it falls in, without anything saying why.
local function check_orphans(groups, entries)
   local spent, order, lines = {}, {}, {}

   for _, entry in ipairs(entries) do
      local held = false
      for _, group in pairs(groups) do
         held = held or stats.matches(entry, group.match)
      end

      if not held then
         if not spent[entry.category] then
            spent[entry.category] = 0
            lines[entry.category] = {}
            table.insert(order, entry.category)
         end
         spent[entry.category] = spent[entry.category] + entry.minutes
         table.insert(lines[entry.category], entry.line)
      end
   end

   if #order == 0 then
      vim.health.ok("every entry in the log is matched by some group")
      return
   end

   table.sort(order, function(one, other)
      return spent[one] > spent[other]
   end)

   for _, category in ipairs(order) do
      local at = lines[category]
      local shown = {}
      for i = 1, math.min(5, #at) do
         table.insert(shown, tostring(at[i]))
      end
      local where = "line " .. table.concat(shown, ", ")
      if #at > #shown then
         where = where .. " and " .. (#at - #shown) .. " more"
      end

      vim.health.error(("%s: %dh%02dm in the log that no group matches (%s)"):format(category, spent[category] / 60, spent[category] % 60, where), { "Give it a group, or add its prefix to the match list of one that should hold it." })
   end
end

-- An entry whose chain the tasks table never offers. It was typed by hand rather than completed, so
-- it is as likely to be a slip as a new task, and either way the completion will not offer it again.
local function check_tasks(tasks, entries)
   local chains = {}
   for category, listed in pairs(tasks) do
      if #listed == 0 then
         table.insert(chains, category)
      end
      for _, task in ipairs(listed) do
         table.insert(chains, category .. ": " .. task)
      end
   end

   local spent, order, lines = {}, {}, {}

   for _, entry in ipairs(entries) do
      if not stats.matches(entry, chains) then
         if not spent[entry.task] then
            spent[entry.task] = 0
            lines[entry.task] = {}
            table.insert(order, entry.task)
         end
         spent[entry.task] = spent[entry.task] + entry.minutes
         table.insert(lines[entry.task], entry.line)
      end
   end

   if #order == 0 then
      vim.health.ok("every entry in the log is one the tasks table offers")
      return
   end

   table.sort(order, function(one, other)
      return spent[one] > spent[other]
   end)

   for _, task in ipairs(order) do
      local at = lines[task]
      local shown = {}
      for i = 1, math.min(5, #at) do
         table.insert(shown, tostring(at[i]))
      end
      local where = "line " .. table.concat(shown, ", ")
      if #at > #shown then
         where = where .. " and " .. (#at - #shown) .. " more"
      end

      vim.health.warn(("%s: %dh%02dm written but not in the tasks table (%s)"):format(task, spent[task] / 60, spent[task] % 60, where), { "Add it to the tasks table so the completion offers it, or correct the entries." })
   end
end

local function shares(one, other)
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

-- What a day is asked for against what a day holds. A target larger than the windows its groups are
-- scheduled for can never be reached, and a day asked for more than twenty four hours is a plan
-- that was never going to work whatever happens in it.
local function check_hours(budget, schedule)
   local quiet = true

   for _, name in ipairs(DAYS) do
      local date = day_named(name)
      local rows = stats.schedule_for(schedule, date)
      local asked = 0

      for _, group in ipairs({ budget.protected or {}, budget.capped or {} }) do
         for _, slot in ipairs(group) do
            local target = stats.target(slot, { date })
            asked = asked + target

            -- Only a protected slot is measured against its windows. A cap is a ceiling and is
            -- meant to sit inside a window shared with other things.
            if target > 0 and group == budget.protected then
               local room = 0
               for _, row in ipairs(rows) do
                  if shares(row.group, slot.group) then
                     room = room + require("timelog.clock").length(row)
                  end
               end

               if room < target then
                  quiet = false
                  vim.health.error(
                     ("%s: %s asks for %dh%02dm but the schedule gives it %dh%02dm"):format(name, slot.label or "a slot", target / 60, target % 60, room / 60, room % 60),
                     { "Lower the hours, or give the group more of the day." }
                  )
               end
            end
         end
      end

      if asked > 24 * 60 then
         quiet = false
         vim.health.error(("%s: the budget asks for %dh%02dm of a day that holds 24h"):format(name, asked / 60, asked % 60))
      end
   end

   if quiet then
      vim.health.ok("every target fits the day and the windows it is scheduled for")
   end
end

-- A name written twice in the same table. Lua keeps only the last of them, so the first is silently
-- lost and the table read back can never show it. The file has to be read as text to find it, and
-- the braces have to be counted along the way, because the same name in two different tables is not
-- a mistake at all.
local function check_duplicates()
   local path = config.settings_path()
   if not path or vim.fn.filereadable(path) == 0 then
      return
   end

   local stack, seen, said = {}, {}, false

   for number, line in ipairs(vim.fn.readfile(path)) do
      local opens = select(2, line:gsub("{", ""))
      local closes = select(2, line:gsub("}", ""))
      local name = line:match("^%s*([%w_]+)%s*=%s*{")

      if name then
         local key = table.concat(stack, ".") .. "." .. name
         if seen[key] then
            said = true
            vim.health.error(("%s is written twice in the same table, on lines %d and %d"):format(name, seen[key], number), { "Lua keeps only the last of them, so the first does nothing at all." })
         end
         seen[key] = number
      end

      if opens > closes then
         -- A table that opened and did not close is what the lines under it belong to. One with no
         -- name of its own is an entry of a list, told apart by the line it opened on.
         table.insert(stack, name or ("[" .. number .. "]"))
      elseif closes > opens then
         for _ = 1, math.min(closes - opens, #stack) do
            table.remove(stack)
         end
      end
   end

   if not said then
      vim.health.ok("no name is written twice in the same table")
   end
end

-- A key on a task line that the plugin does not act on. Keys of your own are allowed and kept, so
-- this is a list rather than an error: a key here is either yours or a name misspelt, and the two
-- look exactly alike from the outside.
local function check_keys()
   local tasklist = require("timelog.tasklist")

   local known, names, letters = {}, {}, {}
   for name, letter in pairs(tasklist.KEYS) do
      known[name] = true
      known[letter] = true
      table.insert(names, name)
      table.insert(letters, letter)
   end
   table.sort(names)
   table.sort(letters)

   local odd, seen = {}, {}

   for _, task in ipairs(tasklist.all()) do
      for name in pairs(task.fields or {}) do
         if not known[name] and not seen[name] then
            seen[name] = true
            table.insert(odd, ("%s, first on line %d"):format(name, task.line))
         end
      end
   end

   if #odd == 0 then
      vim.health.ok("every key on a task line is one the plugin acts on")
      return
   end

   table.sort(odd)

   for _, line in ipairs(odd) do
      vim.health.warn("nothing is done with " .. line, {
         ("The keys acted on are %s, or %s."):format(table.concat(names, ", "), table.concat(letters, ", ")),
      })
   end
end

----------------------------------------------------------------------

function M.check()
   vim.health.start("timelog")

   local home = config.home()
   if not home then
      vim.health.error("LOGS_HOME is not set, so nothing can be read")
      return
   end
   vim.health.ok("LOGS_HOME is " .. home)

   local settings = config.settings_path()
   if vim.fn.filereadable(settings) == 0 then
      vim.health.error("no config.lua in LOGS_HOME, so the plugin registers nothing")
      return
   end
   vim.health.ok("reading " .. settings)

   local path = config.timelog()
   if vim.fn.filereadable(path) == 0 then
      vim.health.error("no log.txt in LOGS_HOME")
      return
   end

   local entries = log.entries(path)
   vim.health.ok(("log.txt holds %d entries"):format(#entries))

   local groups, budget, schedule = config.groups(), config.budget(), config.schedule()

   vim.health.start("timelog: the schedule")
   check_schedule(schedule)

   vim.health.start("timelog: hours")
   check_hours(budget, schedule)

   vim.health.start("timelog: names")
   check_duplicates()
   check_names(groups, budget, schedule)
   check_days(budget, schedule)

   vim.health.start("timelog: matches")
   check_orphans(groups, entries)
   check_matches(groups, entries)

   vim.health.start("timelog: tasks")
   check_tasks(config.tasks(), entries)
   check_keys()
end

return M
