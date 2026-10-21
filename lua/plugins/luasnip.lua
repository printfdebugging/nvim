local luasnip_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "LuaSnip")
local friendly_snippets_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "friendly-snippets")

return {
   dir = luasnip_dir,
   version = "v2.*",
   build = "make install_jsregexp",
   dependencies = {
      { dir = friendly_snippets_dir },
   },
   config = function()
      require("luasnip.loaders.from_vscode").lazy_load()
      local ls = require("luasnip")

      local s = ls.snippet
      local i = ls.insert_node
      local f = ls.function_node
      local t = ls.text_node
      local d = ls.dynamic_node
      local sn = ls.snippet_node
      local fmt = require("luasnip.extras.fmt").fmt

      ls.add_snippets("markdown", {
         s(
            "file",
            fmt(
               [[
```<>,linenos
{{ codeblock(path="<>") }}
```
				    ]],
               {
                  i(1),
                  i(2),
               },
               {
                  delimiters = "<>",
               }
            )
         ),

         s(
            "meta",
            fmt(
               [[
---
title: <>
tags: <>
description: <>
date: <>
---
        ]],
               {
                  i(1),
                  i(2),
                  i(3),
                  i(4),
               },
               {
                  delimiters = "<>",
               }
            )
         ),
      })

      -- The contents of a log is written from the tags the headings carry, so the same module holds
      -- the widths and builds the lines these snippets write.
      local helptoc = require("config.core.helptoc")
      local DASH_WIDTH = helptoc.TEXT_WIDTH

      -- The tag of a dated entry is the moment it was written, which is the one thing about an
      -- entry that no other entry of the same log shares.
      local function heading_lines()
         local user = vim.trim(vim.fn.system("whoami"))
         local date = vim.trim(vim.fn.system("date"))
         local prefix = helptoc.tag_prefix(0)
         local tag = nil
         if prefix then
            tag = helptoc.unique_tag(0, prefix .. "-" .. vim.fn.strftime("%Y-%m-%d-%H%M"))
         end
         return helptoc.entry_lines(user, date, tag)
      end

      local function title_line()
         return vim.fn.expand("%:t")
      end

      local function subheading_line(buf, text)
         local prefix = helptoc.tag_prefix(buf)
         local tag = nil
         if prefix then
            tag = helptoc.unique_tag(buf, helptoc.heading_tag(prefix, text))
         end
         return helptoc.section_line(text, tag)
      end

      -- Ask for one line of text in a small window that floats over the line the text will land
      -- on, centred across the same width the heading dashes span. The answer arrives through
      -- on_confirm, and a cancelled prompt passes nil instead.
      local INPUT_WIDTH = 40

      local function float_input(prompt, target_win, target_row, on_confirm)
         local buf = vim.api.nvim_create_buf(false, true)
         -- The border adds a column on each side, so the box is one wider than its text area.
         local col = math.max(0, math.floor((DASH_WIDTH - (INPUT_WIDTH + 2)) / 2))
         local win = vim.api.nvim_open_win(buf, true, {
            relative = "win",
            win = target_win,
            bufpos = { target_row - 1, 0 },
            row = 0,
            col = col,
            width = INPUT_WIDTH,
            height = 1,
            style = "minimal",
            border = "rounded",
            title = " " .. prompt .. " ",
            title_pos = "center",
         })

         local function finish(accept)
            local text = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
            vim.api.nvim_win_close(win, true)
            on_confirm(accept and text or nil)
         end

         vim.keymap.set({ "i", "n" }, "<CR>", function()
            finish(true)
         end, { buffer = buf })
         for _, key in ipairs({ "<Esc>", "<C-c>" }) do
            vim.keymap.set({ "i", "n" }, key, function()
               finish(false)
            end, { buffer = buf })
         end

         vim.cmd("startinsert")
      end

      -- The prompt runs after the snippet has finished expanding, so the line it writes goes in
      -- from here rather than out of a snippet node. LuaSnip evaluates a function node several
      -- times for one expansion, so the flag keeps a single prompt on screen.
      local subheading_prompt_open = false

      local function prompt_subheading()
         if subheading_prompt_open then
            return ""
         end
         subheading_prompt_open = true

         local win = vim.api.nvim_get_current_win()
         local buf = vim.api.nvim_win_get_buf(win)
         local row = vim.api.nvim_win_get_cursor(win)[1]

         vim.schedule(function()
            float_input("Subheading", win, row, function(text)
               subheading_prompt_open = false
               if not text then
                  return
               end
               vim.api.nvim_buf_set_lines(buf, row - 1, row, false, { subheading_line(buf, text), "" })
               vim.api.nvim_win_set_cursor(win, { row + 1, 0 })
               vim.cmd("startinsert")
            end)
         end)

         return ""
      end

      ls.add_snippets("help", {
         s("heading", { f(heading_lines), t({ "", "" }) }),
         s("subheading", { f(prompt_subheading) }),
         s("title", fmt("*<>*", { f(title_line) }, { delimiters = "<>" })),

         s(
            "codeblock",
            fmt(
               [[
  >{}
      {}
  <
                      ]],
               {
                  i(1),
                  i(2),
               },
               {
                  delimiters = "{}",
               }
            )
         ),
      })

      -- The table a timelog task may carry: how much it matters, when it is wanted by, the day it
      -- starts being shown, the days it comes round on and the time of day it happens at. Every key
      -- has a single letter that means the same thing, and the dates are worked out when the
      -- snippet is used rather than when Neovim starts.
      -- Today's date as a stop of its own rather than as fixed text, so it arrives selected and is
      -- either accepted by tabbing past it or typed over. A dynamic node is what makes that
      -- possible: it is built when the snippet is used, so the date is right, and what it returns
      -- holds a real insert node.
      local function today(index)
         return d(index, function()
            return sn(nil, { i(1, os.date("%Y-%m-%d")) })
         end, {})
      end

      ls.add_snippets("text", {
         s(
            "meta",
            fmt('{{ priority = {}, deadline = "{} {}", from = "{}", every = "{}", at = "{}" }}', {
               i(1, "3"),
               today(2),
               i(3, "18:00"),
               today(4),
               i(5, "thu"),
               i(6, "10:00"),
            })
         ),

         s(
            "due",
            fmt('{{ priority = {}, deadline = "{} {}" }}', {
               i(1, "3"),
               today(2),
               i(3, "18:00"),
            })
         ),

         s("on", fmt('{{ on = "{}" }}', { today(1) })),

         s("from", fmt('{{ from = "{}", to = "{}" }}', { today(1), today(2) })),

         s(
            "every",
            fmt('{{ every = "{}", at = "{}" }}', {
               i(1, "thu"),
               i(2, "10:00"),
            })
         ),
      })
   end,
}
