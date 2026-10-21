----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- Completion of timelog entries from the tag files under LOGS_HOME. A tag file holds one chain of
-- tags per line, the pieces of it separated by a colon and a space:
--
-- Completing in a file under LOGS_HOME matches what has been typed against the last tag of every
-- chain, and writes the head of a log line for the chain that is picked:
--
-- The cursor lands after the closing colon and space, where the text of the entry goes.

local M = {}

-- The files under LOGS_HOME that hold tag chains. The name of the file without its extension is
-- the second field of a log line, so office.txt gives "office".
local TAG_FILES = {
   "office.txt",
   "chores.txt",
   "sleep.txt",
   "health.txt",
   "reading.txt",
   "writing.txt",
   "tooling.txt",
   "projects.txt",
   "wasted.txt",
}

-- The head of a task list is a comment, and a line of a log opens with a date, so a line of tags is
-- anything else that carries text.
local function is_tag_line(line)
   return line ~= "" and not line:match("^#") and not line:match("^%d%d%d%d%-%d%d%-%d%d")
end

-- The tags of each file, held from one completion to the next and read again once the file has been
-- written. The modification time and the size together tell a rewrite apart from the copy in hand,
-- which saves reading a couple of thousand lines on every keystroke.
local tag_cache = {}

local function read_tags(path, name)
   local stat = vim.uv.fs_stat(path)
   if not stat then
      tag_cache[path] = nil
      return {}
   end

   local held = tag_cache[path]
   if held and held.mtime == stat.mtime.sec and held.size == stat.size then
      return held.tags
   end

   local tags = {}
   for _, line in ipairs(vim.fn.readfile(path)) do
      line = vim.trim(line)
      if is_tag_line(line) then
         table.insert(tags, {
            chain = line,
            last = vim.trim(line:match("([^:]*)$")),
            source = name,
         })
      end
   end

   tag_cache[path] = { mtime = stat.mtime.sec, size = stat.size, tags = tags }
   return tags
end

local function logs_home()
   local dir = vim.env.LOGS_HOME
   if dir == nil or dir == "" then
      return nil
   end
   return vim.fs.normalize(dir)
end

-- Every tag chain of every tag file, in the order the files are named.
local function all_tags()
   local dir = logs_home()
   if not dir then
      return {}
   end

   local tags = {}
   for _, file in ipairs(TAG_FILES) do
      local name = file:gsub("%.txt$", "")
      vim.list_extend(tags, read_tags(vim.fs.joinpath(dir, file), name))
   end
   return tags
end

local source = {}

function source.new()
   return setmetatable({}, { __index = source })
end

function source:get_debug_name()
   return "gtimelog"
end

-- A tag holds letters, digits, hyphens, underscores and the asterisk that opens a project code, so
-- all of those count as part of the word being completed. The hyphen sits at the end of the
-- collection, where it stands for itself rather than for a range.
function source:get_keyword_pattern()
   return [[[0-9A-Za-z_*-]\+]]
end

function source:complete(params, callback)
   -- The date and the name of the tag file only make a line when the word being completed opens
   -- one. Further along a line, where a head is already written, the completion is the tags alone.
   local head = params.context.cursor_before_line:sub(1, params.offset - 1)
   local opens_line = head:match("^%s*$") ~= nil
   local stamp = os.date("%Y-%m-%d %H:%M %z")

   local items = {}
   for _, tag in ipairs(all_tags()) do
      local text = tag.chain .. ": "
      if opens_line then
         text = stamp .. ": " .. tag.source .. ": " .. text
      end
      table.insert(items, {
         label = tag.chain,
         labelDetails = { description = tag.source },
         filterText = tag.last,
         word = tag.last,
         insertText = text,
         kind = require("cmp.types").lsp.CompletionItemKind.Text,
      })
   end

   callback({ items = items, isIncomplete = false })
end

local registered = false

-- Turn the tag completion on for the buffer in hand. The tag chains are the first group of sources,
-- so a word that matches one of them offers nothing else, and paths and words from the buffer are
-- there for a word that matches none. An entry carries a whole chain of tags, which is wider than
-- the menu shows elsewhere, so this drops the icon and the width limit of the usual formatting.
function M.attach()
   local cmp = require("cmp")
   if not registered then
      cmp.register_source("gtimelog", source.new())
      registered = true
   end

   cmp.setup.buffer({
      sources = cmp.config.sources({ { name = "gtimelog" } }, { { name = "path" }, { name = "buffer" } }),
      formatting = {
         fields = { "abbr", "menu" },
         format = function(_, vim_item)
            return vim_item
         end,
      },
   })
end

-- A file under LOGS_HOME is a log to write entries in, apart from the tag files themselves.
local function is_log_file(path)
   local dir = logs_home()
   if not dir or path == "" then
      return false
   end

   path = vim.fs.normalize(path)
   if path:sub(1, #dir + 1) ~= dir .. "/" then
      return false
   end

   for _, file in ipairs(TAG_FILES) do
      if path == vim.fs.joinpath(dir, file) then
         return false
      end
   end
   return true
end

local gtimelog_group = vim.api.nvim_create_augroup("Gtimelog", { clear = true })
vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
   pattern = "*",
   group = gtimelog_group,
   callback = function(args)
      if args.buf == vim.api.nvim_get_current_buf() and is_log_file(vim.api.nvim_buf_get_name(args.buf)) then
         M.attach()
      end
   end,
})

return M
