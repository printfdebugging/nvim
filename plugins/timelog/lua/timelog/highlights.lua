----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

-- The colours the dashboard uses, taken from the sixteen the terminal was started with. Neovim
-- keeps that palette in the terminal_color_ variables, so a red here is the red of the theme the
-- terminal is wearing rather than one this plugin picked.

local M = {}

local FALLBACK = {
   [1] = "#cc241d",
   [2] = "#98971a",
   [3] = "#d79921",
   [4] = "#458588",
   [8] = "#928374",
   [9] = "#fb4934",
   [10] = "#b8bb26",
   [11] = "#fabd2f",
   [12] = "#83a598",
   [13] = "#d3869b",
}

-- The window background lifted a little, which is what a heading sits on. Taking it from Normal
-- rather than from the palette keeps it a shade of the theme in hand rather than a colour of its
-- own, so a heading reads as a raised strip and not as a highlight.
local function raised_background()
   local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
   local background = normal.bg and ("#%06x"):format(normal.bg) or "#1d2021"
   local shift = vim.o.background == "dark" and 9 or -9
   return require("volt.color").change_hex_lightness(background, shift)
end

local function terminal(index)
   local colour = vim.g["terminal_color_" .. index]
   if type(colour) == "string" and colour:match("^#%x%x%x%x%x%x$") then
      return colour
   end
   return FALLBACK[index]
end

-- The five steps of the activity map, from a day with nothing logged to a day that reached
-- everything it was asked for.
-- The colours lualine dresses a named section in, where lualine has set them. The tabs borrow those
-- so they sit in the theme the way the status line does, and a plain strip stands in where lualine
-- is not loaded. The groups are read again on every draw, which is what picks a theme change up.
local function lualine(name, fallback)
   local held = vim.api.nvim_get_hl(0, { name = name, link = false })
   if not held.bg then
      return fallback
   end
   return {
      fg = held.fg and ("#%06x"):format(held.fg) or nil,
      bg = ("#%06x"):format(held.bg),
      bold = held.bold,
   }
end

-- The groups made for a row drawn on a strip, kept from one draw to the next and thrown away when
-- the colours are worked out again.
local variants = {}

-- The same foreground on the heading's background, in bold. A row can then be given a strip without
-- everything written on it collapsing to one colour.
function M.on_strip(name)
   if variants[name] then
      return variants[name]
   end

   local fg = vim.api.nvim_get_hl(0, { name = name, link = false }).fg
   local bg = vim.api.nvim_get_hl(0, { name = "TimelogHeading", link = false }).bg
   local made = "TimelogOn" .. name:gsub("%W", "")

   vim.api.nvim_set_hl(0, made, {
      fg = fg and ("#%06x"):format(fg) or nil,
      bg = bg and ("#%06x"):format(bg) or nil,
      bold = true,
   })

   variants[name] = made
   return made
end

function M.setup()
   variants = {}
   -- The middle section of the status line dresses the headings and the tabs that are not in use,
   -- and the section beside it dresses the one that is.
   local quiet = lualine("lualine_c_normal", { fg = terminal(8), bg = raised_background() })

   local groups = {
      TimelogDim = { fg = terminal(8) },
      TimelogRed = { fg = terminal(9) },
      TimelogYellow = { fg = terminal(11) },
      TimelogGreen = { fg = terminal(2) },
      TimelogBrightGreen = { fg = terminal(10) },
      TimelogBlue = { fg = terminal(12) },
      TimelogPurple = { fg = terminal(13) },
      TimelogTrack = { fg = terminal(8) },
      TimelogFrame = { fg = terminal(8) },
      TimelogTitle = { fg = terminal(4), bold = true },
      TimelogHeading = vim.tbl_extend("force", quiet, { bold = true }),
      TimelogTab = quiet,
      TimelogStrip = { bg = lualine("lualine_c_normal", { bg = raised_background() }).bg },
      TimelogTabOn = lualine("lualine_b_normal", { fg = raised_background(), bg = terminal(4), bold = true }),
   }

   -- Anything named in config.lua replaces what was worked out above.
   for name, value in pairs(require("timelog.config").highlights()) do
      groups[name] = value
   end

   for name, value in pairs(groups) do
      vim.api.nvim_set_hl(0, name, value)
   end
end

M.LEVELS = { "TimelogDim", "TimelogRed", "TimelogYellow", "TimelogGreen", "TimelogBrightGreen" }

-- The mark each step is drawn with. A day that was kept gets a tick and a day that was not gets a
-- cross, so a year of them reads without having to hold the colours in mind. The marks table of
-- budget.lua replaces any of them.
local DEFAULT_MARKS = {
   none = "·",
   bad = "󰅗",
   fair = "󰅗",
   good = "󰄬",
   best = "󰄬",
   now = "󰄱",
   protected = "󰌾",
   open = "󰿆",
   unplanned = "?",
   done = "󰄲",
   todo = "󰄰",
   clock = "󰥔",
   stray = "-",
}

function M.marks(budget)
   local held = vim.tbl_extend("force", DEFAULT_MARKS, (budget or {}).marks or {})
   return {
      held.none,
      held.bad,
      held.fair,
      held.good,
      held.best,
      now = held.now,
      protected = held.protected,
      open = held.open,
      unplanned = held.unplanned,
      done = held.done,
      todo = held.todo,
      clock = held.clock,
      stray = held.stray,
      wide = held.wide,
   }
end

-- Which of the five steps a day's score falls on. A day with nothing logged is the first step and
-- never counts as a bad day, because an empty day is not a day that went wrong.
function M.level(score, logged, budget)
   if not logged then
      return 1
   end
   local bounds = budget.score or {}
   local good, fair = bounds.good or 80, bounds.fair or 50

   if score >= 100 then
      return 5
   elseif score >= good then
      return 4
   elseif score >= fair then
      return 3
   end
   return 2
end

return M
