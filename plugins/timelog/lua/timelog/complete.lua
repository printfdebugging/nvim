----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Completion of timelog entries from the tasks of config.lua, which map a category to the tasks
-- under it. A log line is a stamp, the category, the task and then whatever text the entry carries:
--
--     2026-09-13 19:11 +0530: office: cool: 1234: fix the crash
--
-- A category whose list is empty, or that holds an empty string, stands on its own. That is how a
-- task belonging under nothing is written, such as travel or shopping:
--
--     2026-09-13 19:11 +0530: travel: to the airport
--
-- Completing at the start of a line writes the stamp as well. Further along it writes the category
-- and the task alone. The cursor lands after the closing colon and space, where the text goes.

local config = require("timelog.config")

local M = {}

-- The chains held from one completion to the next, read again once config.lua has been written.
-- The modification time and the size together tell a rewrite apart from the copy in hand.
local cache = {}

local function chains()
   local path = config.settings_path()
   if not path then
      return {}
   end

   local stat = vim.uv.fs_stat(path)
   if not stat then
      cache = {}
      return {}
   end

   if cache.mtime == stat.mtime.sec and cache.size == stat.size then
      return cache.chains
   end

   local found = {}

   for category, tasks in pairs(config.tasks()) do
      local named = false

      for _, task in ipairs(tasks) do
         if task ~= "" then
            named = true
            table.insert(found, {
               category = category,
               chain = category .. ": " .. task,
               last = vim.trim(task:match("([^:]*)$")),
            })
         end
      end

      -- A category with nothing under it is a task in its own right.
      if not named then
         table.insert(found, { category = category, chain = category, last = category })
      end
   end

   table.sort(found, function(one, other)
      return one.chain < other.chain
   end)

   cache = { mtime = stat.mtime.sec, size = stat.size, chains = found }
   return found
end

local source = {}

function source.new()
   return setmetatable({}, { __index = source })
end

function source:get_debug_name()
   return "timelog"
end

-- A task holds letters, digits, dots, slashes, hyphens, underscores and the asterisk that opens a
-- project code, so all of those count as part of the word being completed. A version such as 26.04
-- would otherwise end at its dot. The hyphen sits at the end of the collection, where it stands for
-- itself rather than for a range.
function source:get_keyword_pattern()
   return [[[0-9A-Za-z_*./#-]\+]]
end

function source:complete(params, callback)
   local head = params.context.cursor_before_line:sub(1, params.offset - 1)
   local opens_line = head:match("^%s*$") ~= nil
   local stamp = os.date("%Y-%m-%d %H:%M %z")

   local items = {}
   for _, chain in ipairs(chains()) do
      local text = chain.chain .. ": "
      if opens_line then
         text = stamp .. ": " .. text
      end
      table.insert(items, {
         label = chain.chain,
         labelDetails = { description = chain.category },
         filterText = chain.chain,
         word = chain.last,
         insertText = text,
         kind = require("cmp.types").lsp.CompletionItemKind.Text,
      })
   end

   callback({ items = items, isIncomplete = false })
end

-- The other file under LOGS_HOME that is written by hand. A line of it is the chain an entry would
-- be filed under and then what is to be done, so the same chains the log is written with are
-- offered, with the checkbox and the bar around them.
local tasks_source = {}

function tasks_source.new()
   return setmetatable({}, { __index = tasks_source })
end

function tasks_source:get_debug_name()
   return "timelog-tasks"
end

function tasks_source:get_keyword_pattern()
   return [[[0-9A-Za-z_*./#-]\+]]
end

function tasks_source:complete(params, callback)
   local head = params.context.cursor_before_line:sub(1, params.offset - 1)
   local opens_line = head:match("^%s*[%-%[%]xX ]*$") ~= nil

   local items = {}
   for _, chain in ipairs(chains()) do
      table.insert(items, {
         label = chain.chain,
         labelDetails = { description = chain.category },
         filterText = chain.chain,
         word = chain.last,
         insertText = (opens_line and "- [ ] " or "") .. chain.chain .. " | ",
         kind = require("cmp.types").lsp.CompletionItemKind.Text,
      })
   end

   callback({ items = items, isIncomplete = false })
end

local registered = false

-- Turn the completion on for the buffer in hand. The tasks of tasks.lua are the only source, since
-- words taken from the log itself are whatever was typed there before and offer nothing a real task
-- does not. An entry carries a whole chain, which is wider than the menu shows elsewhere, so this
-- drops the icon and the width limit of the usual formatting.
function M.attach(which)
   local ok, cmp = pcall(require, "cmp")
   if not ok then
      return
   end

   if not registered then
      cmp.register_source("timelog", source.new())
      cmp.register_source("timelog-tasks", tasks_source.new())
      registered = true
   end

   cmp.setup.buffer({
      sources = cmp.config.sources({ { name = which == "tasks" and "timelog-tasks" or "timelog" } }),
      formatting = {
         fields = { "abbr", "menu" },
         format = function(_, item)
            return item
         end,
      },
   })
end

-- Which of the two hand written files under LOGS_HOME this is, and nothing where it is neither.
function M.kind_of(path)
   local home = config.home()
   if not home or path == "" then
      return nil
   end

   path = vim.fs.normalize(path)
   if path:sub(1, #home + 1) ~= home .. "/" or path:sub(-4) ~= ".txt" then
      return nil
   end

   return path:match("tasks%.txt$") and "tasks" or "log"
end

return M
