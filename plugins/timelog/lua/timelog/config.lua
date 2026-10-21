----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Everything the plugin reads, out of $LOGS_HOME/config.lua. Without that file there is nothing to
-- draw and nothing to complete, so the plugin does not start at all.

local M = {}

local function home()
   local dir = vim.env.LOGS_HOME
   if dir == nil or dir == "" then
      return nil
   end
   return vim.fs.normalize(dir)
end

M.home = home

function M.path(name)
   local dir = home()
   return dir and vim.fs.joinpath(dir, name) or nil
end

function M.timelog()
   return M.path("log.txt")
end

function M.settings_path()
   return M.path("config.lua")
end

-- The file, held from one read to the next. Scoring a year asks for the plan of every day in it, and
-- reading the file that many times would be felt.
local cache = {}

-- Drop what was read, so the next read takes the file again. A file that loads others through
-- dofile changes without its own stamp changing, and the stamp is all the cache watches.
function M.forget()
   cache = {}
end

local function settings()
   local path = M.settings_path()
   if not path then
      return {}
   end

   local stat = vim.uv.fs_stat(path)
   if not stat then
      cache = {}
      return {}
   end

   if cache.mtime == stat.mtime.sec and cache.size == stat.size then
      return cache.held
   end

   local held = {}
   local chunk, message = loadfile(path)

   if not chunk then
      vim.notify("timelog: " .. message, vim.log.levels.ERROR)
   else
      local ok, value = pcall(chunk)
      if not ok then
         vim.notify("timelog: " .. tostring(value), vim.log.levels.ERROR)
      elseif type(value) ~= "table" then
         vim.notify(("timelog: %s returned %s rather than a table"):format(path, type(value)), vim.log.levels.ERROR)
      else
         held = value
      end
   end

   cache = { mtime = stat.mtime.sec, size = stat.size, held = held }
   return held
end

-- The label and the match list a row names through its group, where it has not given its own. The
-- group may be one name or a list of them, and a row spanning several takes the entries of all of
-- them and the names joined. A row that names no group, or only names that are not defined, is left
-- exactly as it was written.
local function resolve(rows, groups)
   for _, row in ipairs(rows or {}) do
      local named = type(row.group) == "string" and { row.group } or row.group
      local match, labels = {}, {}

      for _, name in ipairs(named or {}) do
         local group = groups[name]
         if group then
            vim.list_extend(match, group.match or {})
            table.insert(labels, group.label or name)
         end
      end

      if #match > 0 then
         row.match = row.match or match
         row.label = row.label or table.concat(labels, ", ")
      end

      -- What a row puts up with besides its own work. A name that is a group stands for every prefix
      -- of it, and anything else is a prefix as written. None of it counts towards the row.
      local allowed = type(row.allows) == "string" and { row.allows } or row.allows

      if allowed then
         local held = {}

         for _, name in ipairs(allowed) do
            local group = groups[name]
            if group then
               vim.list_extend(held, group.match or {})
            else
               table.insert(held, name)
            end
         end

         row.allows = held
      end
   end
end

-- The plans, newest last. A file that gives a schedule and a budget of its own rather than a list of
-- plans has one plan that has always been in force, so nothing has to be written until a second one
-- is wanted.
local function plans()
   local held = settings()
   if held.plans and #held.plans > 0 then
      return held.plans
   end
   return { { schedule = held.schedule, budget = held.budget } }
end

-- The plan in force on a date, which is the latest one that had begun by then. Before the first
-- plan there is none, and a day then is measured against nothing.
local function plan_for(date)
   local found

   -- Only the day of a since is compared here. Where it names a time as well, the day it names is
   -- the day the plan takes over, and the hours of that day before it are held back by schedule.
   for _, plan in ipairs(plans()) do
      local begun = not plan.since or date >= plan.since:sub(1, 10)
      local later = not found or (plan.since or "") >= (found.since or "")
      if begun and later then
         found = plan
      end
   end

   return found or {}
end

-- The groups and the tasks may be written inside a plan as well as beside it. A plan that gives its
-- own is the whole of them for the days it is in force, so a group or a task left out of it is one
-- that is no longer kept from that day on.
function M.groups(date)
   local plan = plan_for(date or os.date("%Y-%m-%d"))
   return plan.groups or settings().groups or {}
end

function M.tasks(date)
   local plan = plan_for(date or os.date("%Y-%m-%d"))
   return plan.tasks or settings().tasks or {}
end

function M.budget(date)
   local budget = vim.deepcopy(plan_for(date or os.date("%Y-%m-%d")).budget or {})
   local groups = M.groups(date)

   budget.marks = budget.marks or settings().marks
   resolve(budget.protected, groups)
   resolve(budget.capped, groups)

   return budget
end

-- The rows of the plan in force on a date. Where the plan began part way through that very day, the
-- rows carry the minute it began, so the hours before it are left unmeasured rather than judged
-- against a plan that did not exist yet.
function M.schedule(date)
   date = date or os.date("%Y-%m-%d")

   local plan = plan_for(date)
   local schedule = vim.deepcopy(plan.schedule or {})
   resolve(schedule, M.groups(date))

   local at = plan.since and plan.since:sub(1, 10) == date and plan.since:match("(%d%d):(%d%d)$")
   if at then
      local hour, minute = plan.since:match("(%d%d):(%d%d)$")
      for _, row in ipairs(schedule) do
         row.since_at = tonumber(hour) * 60 + tonumber(minute)
      end
   end

   return schedule
end

-- How many things still to be done are shown under one row of the timetable. Three where the file
-- says nothing.
function M.tasks_shown()
   return tonumber(settings().tasks_shown) or 3
end

function M.highlights()
   return settings().highlights or {}
end

-- Where a report is submitted, one entry per category. A value opening with a dollar names an
-- environment variable to read instead, which keeps a token out of the file.
function M.server(date)
   local plan = plan_for(date or os.date("%Y-%m-%d"))
   local held = vim.deepcopy(plan.server or settings().server or {})

   for _, entry in pairs(held) do
      for key, value in pairs(entry) do
         if type(value) == "string" and value:sub(1, 1) == "$" then
            entry[key] = vim.env[value:sub(2)]
         end
      end
   end

   return held
end

return M
