local luasnip_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "LuaSnip")
local friendly_snippets_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "friendly-snippets")

return {
	dir = luasnip_dir,
	lazy = true,
	version = "v2.*",
	build = "make install_jsregexp",
	dependencies = {
		{ dir = friendly_snippets_dir },
	},
	config = function()
		require("luasnip.loaders.from_vscode").lazy_load()
		local ls = require("luasnip")
		ls.config.set_config({ update_events = "TextChanged,TextChangedI" })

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

		-- The user name over the output of date, both starting on the column that puts the end of
		-- the date at the textwidth.
		local function signature()
			local date = vim.trim(vim.fn.system({ "date" }))
			local indent = string.rep(" ", math.max(0, helptoc.text_width() - #date))
			return { indent .. "@" .. vim.uv.os_get_passwd().username, indent .. date }
		end

		-- What follows the text of a heading as it is typed: the spaces and the tag that end the line
		-- at the textwidth. The tag is worked out again on every keystroke.
		local function heading_tail(number, text)
			text = vim.trim(text)
			if text == "" then
				return ""
			end
			local buf = vim.api.nvim_get_current_buf()
			local row = vim.api.nvim_win_get_cursor(0)[1]
			local prefix = helptoc.tag_prefix(buf)
			local tag = prefix and helptoc.unique_tag(buf, helptoc.heading_tag(prefix, text), row)
			return helptoc.heading_line(number, text, tag):sub(#number + #text + 2)
		end

		-- A numbered heading of the given level. The number is the one the heading gets where it is
		-- written, and every write of the file numbers the headings again.
		local function heading(level)
			local number
			return {
				f(function()
					number = helptoc.next_number(0, vim.api.nvim_win_get_cursor(0)[1], level)
					return number .. " "
				end),
				i(1),
				f(function(args)
					return heading_tail(number, args[1][1] or "")
				end, { 1 }),
				t({ "", "" }),
			}
		end

		ls.add_snippets("help", {
			s("sign", f(signature)),
			s("heading", heading(1)),
			s("subheading", heading(2)),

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
