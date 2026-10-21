----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- :Stats opens the dashboard beside the log. The panels stack down one half of the window and
-- log.txt fills the other, so an entry can be written next to the numbers it moves.

local complete = require("timelog.complete")
local config = require("timelog.config")
local remote = require("timelog.remote")
local tasklist = require("timelog.tasklist")
local ui = require("timelog.ui")

local M = {}

local WINDOW_OPTIONS = {
   cursorline = false,
   foldcolumn = "0",
   list = false,
   number = false,
   relativenumber = false,
   spell = false,
   wrap = false,
}

local session = {}

local function shut()
   if session.timer then
      session.timer:stop()
      session.timer:close()
      session.timer = nil
   end
   session.buf = nil
   session.alone = nil
   session.tab = nil
end

local function tick()
   session.timer = vim.uv.new_timer()
   session.timer:start(
      60000,
      60000,
      vim.schedule_wrap(function()
         if session.buf and vim.api.nvim_buf_is_valid(session.buf) then
            ui.render()
         else
            shut()
         end
      end)
   )
end

-- Leaving the dashboard. Where Neovim was started for it and holds nothing else, that means leaving
-- Neovim.
local function closer()
   return function()
      local tab = session.tab

      if session.alone and #vim.api.nvim_list_tabpages() == 1 then
         vim.cmd("qall")
      elseif tab and vim.api.nvim_tabpage_is_valid(tab) and #vim.api.nvim_list_tabpages() > 1 then
         vim.cmd(vim.api.nvim_tabpage_get_number(tab) .. "tabclose")
      else
         vim.cmd("close")
      end
   end
end

-- A file over the dashboard, for reading it or adding a line without leaving the numbers. The
-- window goes on q and the file stays loaded, so an unsaved line is still there the next time.
local function float(path, at_end)
   if not path or vim.fn.filereadable(path) == 0 then
      vim.notify("timelog: no " .. vim.fn.fnamemodify(path or "file", ":t"), vim.log.levels.WARN)
      return
   end

   local buf = vim.fn.bufadd(path)
   vim.fn.bufload(buf)

   -- Centred in what the dashboard leaves: the tab line, the heading and its rule stay clear above,
   -- the status line and the command line below.
   local tabs = vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1)
   local top = (tabs and 1 or 0) + 2
   local band = vim.o.lines - top - 2

   local width = math.max(20, vim.o.columns - 9)
   local height = math.max(3, math.min(math.floor(vim.o.lines / 2), band - 2))

   local win = vim.api.nvim_open_win(buf, true, {
      relative = "editor",
      width = width,
      height = height,
      row = top + math.floor((band - height - 2) / 2),
      col = math.floor((vim.o.columns - width) / 2) - 1,
      style = "minimal",
      border = "rounded",
      title = " " .. vim.fn.fnamemodify(path, ":t") .. " ",
   })

   vim.wo[win].number = false
   vim.wo[win].wrap = false
   vim.wo[win].cursorline = false

   vim.keymap.set("n", "q", function()
      if vim.api.nvim_win_is_valid(win) then
         vim.api.nvim_win_close(win, false)
      end
   end, { buffer = buf, nowait = true, silent = true })

   if path == tasklist.path() then
      vim.keymap.set("n", "<CR>", tasklist.toggle, { buffer = buf, desc = "tick or untick this task" })
   end

   if at_end then
      vim.api.nvim_win_set_cursor(win, { vim.api.nvim_buf_line_count(buf), 0 })
   end

   return win
end

local function keymaps(buf)
   local function map(key, action)
      vim.keymap.set("n", key, action, { buffer = buf, nowait = true, silent = true })
   end

   for _, period in ipairs({ "day", "week", "month" }) do
      map(period:sub(1, 1), function()
         ui.set_period(period)
      end)
   end

   map("<CR>", ui.tick)

   map("p", function()
      ui.step(-1)
   end)

   map("n", function()
      ui.step(1)
   end)

   map("t", function()
      float(tasklist.path())
   end)

   -- The log is read from the end, and a line is written under the last one, so it opens there.
   map("l", function()
      float(config.timelog(), true)
   end)

   map(".", ui.today)

   map("r", function()
      config.forget()
      ui.render()
   end)

   map("q", closer())
end

function M.open()
   shut()

   local group = vim.api.nvim_create_augroup("TimelogSession", { clear = true })
   local buf = vim.api.nvim_create_buf(false, true)
   vim.bo[buf].bufhidden = "wipe"
   vim.bo[buf].buftype = "nofile"
   vim.bo[buf].swapfile = false

   -- A tab of its own, unless the one in hand is the empty buffer Neovim starts with and nothing
   -- else. Opening straight into the dashboard, with nvim +Stats, then leaves nothing behind it.
   local here = vim.api.nvim_get_current_buf()
   local untouched = #vim.api.nvim_list_wins() == 1 and vim.api.nvim_buf_get_name(here) == "" and not vim.bo[here].modified and vim.api.nvim_buf_line_count(here) <= 1 and (vim.api.nvim_buf_get_lines(here, 0, 1, false)[1] or "") == ""

   if not untouched then
      vim.cmd.tabnew()
   end

   -- Neovim was started for this and holds nothing else, so closing the dashboard means leaving.
   session.alone = untouched

   local tab = vim.api.nvim_get_current_tabpage()
   local top = vim.api.nvim_get_current_win()
   vim.api.nvim_win_set_buf(top, buf)

   for option, value in pairs(WINDOW_OPTIONS) do
      vim.api.nvim_set_option_value(option, value, { win = top })
   end

   session.buf = buf
   session.tab = tab

   ui.attach(buf, top)
   keymaps(buf)

   vim.api.nvim_create_autocmd("BufWipeout", { buffer = buf, group = group, callback = shut })

   -- The panels are sized from the window, so a window that changes shape is a window that has to
   -- be drawn again.
   vim.api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
      group = group,
      callback = function()
         if session.buf and vim.api.nvim_buf_is_valid(session.buf) then
            ui.render()
         end
      end,
   })

   tick()
end

-- The first argument of :Report and :Submit is the period, and the second is any day inside it.
local function periods(lead, line)
   if #vim.split(line, "%s+") > 2 then
      return { os.date("%Y-%m-%d") }
   end

   return vim.tbl_filter(function(name)
      return name:find(lead, 1, true) == 1
   end, { "day", "week", "month" })
end

local group = vim.api.nvim_create_augroup("Timelog", { clear = true })

-- Without a config.lua under LOGS_HOME there is nothing to draw and nothing to complete, so
-- nothing is registered at all.
function M.setup()
   local path = config.settings_path()
   if not path or vim.fn.filereadable(path) == 0 then
      return
   end

   vim.api.nvim_create_user_command("Stats", M.open, { desc = "timelog dashboard" })

   vim.api.nvim_create_user_command("Report", function(args)
      remote.report(args.fargs[1], args.fargs[2])
   end, { nargs = "*", desc = "print what :Submit would send", complete = periods })

   vim.api.nvim_create_user_command("Submit", function(args)
      remote.submit(args.fargs[1], args.fargs[2])
   end, { nargs = "*", desc = "send a period of entries to the server", complete = periods })

   local function completes(buf)
      local kind = complete.kind_of(vim.api.nvim_buf_get_name(buf))
      if kind then
         vim.api.nvim_buf_call(buf, function()
            complete.attach(kind)
         end)
      end
   end

   vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
      pattern = "*",
      group = group,
      callback = function(args)
         completes(args.buf)
      end,
   })

   -- The plugin loads after the first file is read, so a log opened as the argument to Neovim was
   -- read before there was anything to hear it.
   for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) then
         completes(buf)
      end
   end

   -- Writing an entry changes the numbers and ticking a task changes the timetable, so the
   -- dashboard is read again when either file is saved.
   vim.api.nvim_create_autocmd("BufWritePost", {
      pattern = "*",
      group = group,
      callback = function(args)
         local name = vim.fs.normalize(vim.api.nvim_buf_get_name(args.buf))
         if session.buf and (name == config.timelog() or name == tasklist.path()) then
            ui.render()
         end
      end,
   })
end

return M
