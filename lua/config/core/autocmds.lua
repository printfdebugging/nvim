----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

vim.cmd([[
  augroup NoCursorLine
  autocmd!
  autocmd FileType toggleterm setlocal nocursorline nonumber norelativenumber
  autocmd FileType cmake_tools_terminal setlocal nocursorline nonumber norelativenumber
  augroup END
]])

vim.cmd([[
  :set autoread
  :set laststatus=3
]])

local markdown_no_warnings = vim.api.nvim_create_augroup("CppFormatingWithClangd", { clear = true })
vim.api.nvim_create_autocmd("FileType", {
	pattern = { "markdown" },
	group = markdown_no_warnings,
	callback = function(args)
		vim.api.nvim_create_autocmd("BufEnter", {
			buffer = args.buf,
			group = markdown_no_warnings,
			callback = function()
				vim.diagnostic.config({ virtual_text = false })
			end,
		})
	end,
})

vim.api.nvim_create_user_command("Help", function(opts)
	vim.cmd("tab help " .. opts.args)
end, { nargs = "*" })

-- vim.api.nvim_create_autocmd("FileType", {
--   pattern = "help",
--   callback = function()
--     vim.cmd("resize 25")
--   end,
-- })

-- :ReformatCDocs redraws every /** ... */ block in the file as a box, with the asterisks lined up
-- on the right edge of the widest line. A block that already looks like that is left alone, so a
-- file whose boxes are all in shape comes out of this with the same undo tree and the same cursor
-- position it went in with. Writing a fresh box from scratch is what the box snippet is for.
local function reformat_c_docs(buf)
	local view = vim.fn.winsaveview()
	if require("config.core.commentbox").reformat_buffer(buf) > 0 then
		vim.fn.winrestview(view)
	end
end

vim.api.nvim_create_user_command("ReformatCDocs", function()
	reformat_c_docs(0)
end, {})

local reformat_c_docs_group = vim.api.nvim_create_augroup("ReformatCDocs", { clear = true })
vim.api.nvim_create_autocmd("BufWritePre", {
	pattern = { "*.c", "*.h", "*.cc", "*.cpp", "*.cxx", "*.hpp", "*.hxx", "*.glsl", "*.vert", "*.frag" },
	group = reformat_c_docs_group,
	callback = function(args)
		local current_file_path = vim.fn.expand("%:p")
		local excluded_strings = {
			"automate",
			"scratchpad",
		}

		for _, str in ipairs(excluded_strings) do
			if string.match(current_file_path, str) then
				return
			end
		end

		reformat_c_docs(args.buf)
	end,
})

-- A help file opts out of the contents by carrying "toc=no" in its last few lines. A vim modeline
-- of the set form ignores everything after its closing colon, so "vim: set ft=help: toc=no" is a
-- modeline vim still reads and a marker this reads too. A plain "toc=no" line of its own works as
-- well.
local HELP_TOC_MARKER_LINES = 1

local function help_toc_disabled(buf)
	local count = vim.api.nvim_buf_line_count(buf)
	local from = math.max(0, count - HELP_TOC_MARKER_LINES)
	for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, from, count, false)) do
		if line:match("toc%s*=%s*no") then
			return true
		end
	end
	return false
end

-- Every write of a help file puts the contents of it in step with the headings it carries, and
-- :HelpToc does the same to the file in hand. A heading reaches the contents with a link when it
-- carries a tag of its own.
local function update_help_toc(buf)
	if help_toc_disabled(buf) then
		return false
	end

	-- Renumbering rewrites heading lines, and a heading snippet still being typed would carry its
	-- tag on to whatever text lands in its place, so the snippet ends here.
	if package.loaded["luasnip"] and require("luasnip.session").current_nodes[vim.api.nvim_get_current_buf()] then
		require("luasnip").unlink_current()
	end

	local view = vim.fn.winsaveview()
	local count = vim.api.nvim_buf_line_count(buf)
	local row = require("config.core.helptoc").update_buffer(buf, { create = true })
	if not row then
		return
	end

	-- The contents sits at the top of the file, so text below it moves down by however many lines
	-- it gained, and the view has to move with it to stay on the same words.
	local grown = vim.api.nvim_buf_line_count(buf) - count
	if view.lnum >= row then
		view.lnum = view.lnum + grown
		view.topline = math.max(1, view.topline + grown)
	end
	vim.fn.winrestview(view)
end

vim.api.nvim_create_user_command("HelpToc", function()
	if update_help_toc(0) == false then
		vim.notify("HelpToc: this file carries toc=no", vim.log.levels.INFO)
	end
end, {})

-- :Publish [root] [out] writes the help files of the site whose config.lua is above root, or above
-- the current file, as a website, by default into its build folder. With a bang, links from public
-- notes to private ones are published as plain text instead of stopping the publish.
vim.api.nvim_create_user_command("Publish", function(opts)
	require("config.core.helppublish").publish(opts.fargs[1], opts.fargs[2], { force = opts.bang })
end, { nargs = "*", bang = true, complete = "dir" })

vim.api.nvim_create_autocmd("BufWritePre", {
	pattern = { "*.txt" },
	group = vim.api.nvim_create_augroup("HelpReflow", { clear = true }),
	callback = function(args)
		if vim.bo[args.buf].filetype == "help" then
			require("config.core.helpreflow").reflow(args.buf)
		end
	end,
})

local help_toc_group = vim.api.nvim_create_augroup("HelpToc", { clear = true })
vim.api.nvim_create_autocmd("BufWritePre", {
	pattern = { "*.txt" },
	group = help_toc_group,
	callback = function(args)
		if vim.bo[args.buf].filetype == "help" then
			update_help_toc(args.buf)
		end
	end,
})

vim.api.nvim_create_autocmd({ "BufWinEnter", "BufWritePost", "TextChanged", "TextChangedI" }, {
	group = help_toc_group,
	callback = function(args)
		if vim.bo[args.buf].filetype ~= "help" then
			return
		end
		-- Typing changes only the line under the cursor, so that line alone is drawn again.
		if args.event == "TextChangedI" then
			local row = vim.api.nvim_win_get_cursor(0)[1]
			require("config.core.helptoc").draw_leaders(args.buf, row, row)
			return
		end
		require("config.core.helptoc").draw_leaders(args.buf)
	end,
})

vim.api.nvim_create_autocmd("BufWritePost", {
	group = vim.api.nvim_create_augroup("ReloadConfig", { clear = true }),
	pattern = { vim.fs.normalize(vim.fn.stdpath("config")) .. "/*", vim.fs.normalize(vim.fn.resolve(vim.fn.stdpath("config"))) .. "/*" },
	nested = true,
	callback = function(args)
		require("config.core.config_reload").reload(args.match)
	end,
})
