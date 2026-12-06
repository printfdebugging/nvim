local h = require("helpers")
local config = require("yt.config")
local library = require("yt.library")
local ui = require("yt.ui")

local function fresh()
	ui.close()
	vim.cmd("silent! tabonly")
	vim.o.lines, vim.o.columns = 50, 120
	ui.state = { query = nil, results = {}, selected = 1, searching = false, message = nil, loaded_last = false }
	return h.setup()
end

local function pane(name)
	return ui._view().panes[name]
end

local function lines(name)
	return vim.api.nvim_buf_get_lines(pane(name).buf, 0, -1, false)
end

local function winbar(name)
	return vim.wo[pane(name).win].winbar
end

local function size(name)
	local win = pane(name).win
	local row, col = unpack(vim.api.nvim_win_get_position(win))
	return { row = row, col = col, width = vim.api.nvim_win_get_width(win), height = vim.api.nvim_win_get_height(win) }
end

-- The rows of a window that show text. getwininfo leaves the window bar out.
local function text_rows(name)
	return vim.fn.getwininfo(pane(name).win)[1].height
end

local function near(a, b, message)
	h.ok(math.abs(a - b) <= 1, ("%s: %d and %d differ by more than one"):format(message, a, b))
end

-- The highlight group of the title on a line of a list, which tells the state of its video.
local function title_colour(name, line)
	for _, extmark in ipairs(vim.api.nvim_buf_get_extmarks(pane(name).buf, -1, { line - 1, 9 }, { line - 1, 9 }, { details = true })) do
		if extmark[3] == 9 and extmark[4].hl_group then
			return extmark[4].hl_group
		end
	end
end

local function type_query(query)
	vim.api.nvim_buf_set_lines(pane("prompt").buf, 0, -1, false, { query })
	ui.actions.submit()
	h.wait(function()
		return not ui.state.searching
	end, "the search")
end

local function keys(name)
	local found = {}
	for _, map in ipairs(vim.api.nvim_buf_get_keymap(pane(name).buf, "n")) do
		found[map.lhs] = true
	end
	return found
end

describe("the view", function()
	before_each(fresh)

	it("opens seven ordinary windows in a tab of its own", function()
		local tabs = #vim.api.nvim_list_tabpages()
		ui.open()
		h.eq(tabs + 1, #vim.api.nvim_list_tabpages())
		local wins = vim.api.nvim_tabpage_list_wins(ui._view().tab)
		h.eq(7, #wins)
		for _, win in ipairs(wins) do
			h.eq("", vim.api.nvim_win_get_config(win).relative, "a split, not a floating window")
		end
		h.eq(pane("results").win, vim.api.nvim_get_current_win(), "the cursor starts in the results")
		h.eq("n", vim.api.nvim_get_mode().mode, "in normal mode")
	end)

	it("stacks the downloads, the library, the results and the prompt", function()
		ui.open()
		local order = { "queue", "videos", "results", "prompt" }
		for index, name in ipairs(order) do
			h.eq(0, size(name).col, name .. " starts at the left edge")
			if index > 1 then
				h.ok(size(name).row > size(order[index - 1]).row, name .. " is under " .. order[index - 1])
			end
		end
		near(size("queue").width, size("feeds").width, "the downloads and the RSS feeds share the width")
		h.eq(size("queue").width + 1, size("feeds").col, "the RSS feeds start after the separator")
		h.eq(size("queue").height, size("feeds").height)
		h.eq(vim.o.columns, size("prompt").width, "and so does the prompt")
		h.eq(1, text_rows("prompt"), "the prompt shows one line")
		h.ok(size("results").height > size("videos").height, "the results are the largest list")
		h.ok(size("queue").height > size("videos").height, "the downloads take five rows more than their share")
	end)

	it("splits the library into the videos on the left and the audio on the right", function()
		ui.open()
		local left, right = size("videos"), size("audio")
		near(left.width, right.width, "the halves")
		h.eq(left.width + 1, right.col, "the audio starts after the separator")
		h.eq(left.row, right.row)
		h.eq(left.height, right.height)
	end)

	it("shows the thumbnail in the right half of the results", function()
		ui.open()
		local left, right = size("results"), size("preview")
		near(left.width, right.width, "the halves")
		h.eq(left.width + 1, right.col, "the right half starts after the separator")
		h.eq(left.row, right.row, "the thumbnail starts at the top of the results")
		h.eq(left.height, right.height, "and is as high as they are")
		h.eq(size("audio").col, right.col, "the halves of the results line up with those of the library")
	end)

	it("hides and shows the thumbnail with p, and the lists take the whole width meanwhile", function()
		ui.open()
		h.ok(keys("results").p and keys("queue").p and keys("videos").p and keys("audio").p)
		vim.api.nvim_set_current_win(pane("results").win)
		vim.api.nvim_feedkeys("p", "x", false)
		h.eq(nil, pane("preview"))
		h.eq(6, #vim.api.nvim_tabpage_list_wins(ui._view().tab))
		h.eq(vim.o.columns, size("results").width, "the results take the whole width")
		near(size("videos").width, size("audio").width, "the library keeps its halves")
		h.eq(true, ui.is_open())

		vim.api.nvim_feedkeys("p", "x", false)
		h.ok(pane("preview"), "the thumbnail is back")
		near(size("results").width, size("preview").width, "the halves")
		h.ok(keys("preview").p, "the thumbnail has p too")
	end)

	it("remembers the choice of p when the view opens again, and after a restart", function()
		ui.open()
		ui.actions.toggle_preview()
		ui.close()
		ui.open()
		h.eq(nil, pane("preview"))
		ui.close()

		-- A restart forgets the state of the session, and reads the choice from the state folder.
		ui.state = { query = nil, results = {}, selected = 1, searching = false, message = nil, loaded_last = false }
		ui.open()
		h.eq(nil, pane("preview"), "still hidden after a restart")
		ui.actions.toggle_preview()
		ui.close()
		ui.state = { query = nil, results = {}, selected = 1, searching = false, message = nil, loaded_last = false }
		ui.open()
		h.ok(pane("preview"), "shown again after a restart")
	end)

	it("starts without the thumbnail when the preview option is off and nothing was chosen yet", function()
		config.options.preview = false
		ui.open()
		h.eq(nil, pane("preview"))
	end)

	it("hides only the thumbnail when its window is closed", function()
		ui.open()
		vim.api.nvim_win_close(pane("preview").win, true)
		h.wait(function()
			return vim.o.columns == size("results").width
		end, "the lists to take the whole width")
		h.eq(true, ui.is_open())
		h.eq(nil, pane("preview"))
	end)

	it("carries the title and the keys of each pane in its window bar", function()
		ui.open()
		h.ok(winbar("results"):find("Results", 1, true))
		h.ok(winbar("results"):find("D download  A audio", 1, true))
		h.ok(winbar("queue"):find("Downloads", 1, true))
		h.ok(winbar("feeds"):find("RSS", 1, true))
		h.ok(winbar("videos"):find("Videos", 1, true))
		h.ok(winbar("audio"):find("Audio", 1, true))
		h.ok(winbar("prompt"):find("Search", 1, true))
	end)

	it("lets the cursor move between the panes like any splits", function()
		ui.open()
		vim.api.nvim_set_current_win(pane("results").win)
		vim.cmd("wincmd j")
		h.eq(pane("prompt").win, vim.api.nvim_get_current_win())
		vim.api.nvim_set_current_win(pane("results").win)
		vim.cmd("wincmd l")
		h.eq(pane("preview").win, vim.api.nvim_get_current_win())
		vim.api.nvim_set_current_win(pane("results").win)
		vim.cmd("wincmd k")
		h.eq(pane("videos").win, vim.api.nvim_get_current_win())
		vim.cmd("wincmd l")
		h.eq(pane("audio").win, vim.api.nvim_get_current_win())
		vim.cmd("wincmd k")
		h.eq(pane("feeds").win, vim.api.nvim_get_current_win())
		vim.cmd("wincmd h")
		h.eq(pane("queue").win, vim.api.nvim_get_current_win())
		ui.actions.cycle(1)
		h.eq(pane("feeds").win, vim.api.nvim_get_current_win(), "Tab goes on to the next pane")
		ui.actions.cycle(1)
		h.eq(pane("videos").win, vim.api.nvim_get_current_win(), "from the RSS feeds to the videos")
		ui.actions.cycle(1)
		h.eq(pane("audio").win, vim.api.nvim_get_current_win(), "from the videos to the audio")
	end)

	it("shares out the rows and the width again when the screen changes size", function()
		ui.open()
		local before = { queue = size("queue").height, videos = size("videos").height, results = size("results").height }
		vim.api.nvim_win_set_width(pane("preview").win, 10)
		vim.api.nvim_win_set_width(pane("audio").win, 10)
		vim.api.nvim_win_set_width(pane("feeds").win, 10)
		vim.api.nvim_win_set_height(pane("results").win, 2)
		ui.equalize()
		near(size("queue").width, size("feeds").width, "the halves of the downloads row")
		near(size("results").width, size("preview").width, "the halves of the results")
		near(size("videos").width, size("audio").width, "the halves of the library")
		h.eq(before, { queue = size("queue").height, videos = size("videos").height, results = size("results").height })
		h.eq(1, text_rows("prompt"), "the prompt shows one line")
	end)

	it("stays open in its tab, and :Yt goes back to it", function()
		ui.open()
		local tab = ui._view().tab
		local tabs = #vim.api.nvim_list_tabpages()
		ui.toggle()
		h.ok(vim.api.nvim_get_current_tabpage() ~= tab, "the toggle leaves the view")
		h.eq(true, ui.is_open())
		ui.toggle()
		h.eq(tab, vim.api.nvim_get_current_tabpage())
		h.eq(tabs, #vim.api.nvim_list_tabpages(), "no second view")
	end)

	it("closes with q, and when one of its panes is closed", function()
		local tabs = #vim.api.nvim_list_tabpages()
		ui.open()
		for _, name in ipairs({ "results", "queue", "videos", "audio", "preview" }) do
			h.ok(keys(name).q, name .. " has q")
		end
		ui.close()
		h.eq(tabs, #vim.api.nvim_list_tabpages())

		ui.open()
		vim.api.nvim_win_close(pane("audio").win, true)
		h.wait(function()
			return not ui.is_open()
		end, "the view to close")
		h.eq(tabs, #vim.api.nvim_list_tabpages())
	end)

	it("moves on from the thumbnail with Tab as from the results", function()
		ui.open()
		vim.api.nvim_set_current_win(pane("preview").win)
		ui.actions.cycle(1)
		h.eq(pane("prompt").win, vim.api.nvim_get_current_win())
	end)

	it("closes cleanly when a pane is closed and the view is the only tab", function()
		ui.open()
		vim.cmd("tabonly")
		vim.api.nvim_win_close(pane("results").win, true)
		h.wait(function()
			return not ui.is_open()
		end, "the view to close")
		h.eq(1, #vim.api.nvim_tabpage_list_wins(0), "one window is left")
		h.eq("", vim.bo.buftype, "and it holds an ordinary empty buffer")
	end)

	it("keeps its colours when the colour scheme changes", function()
		ui.open()
		vim.cmd("colorscheme default")
		h.eq("DiagnosticWarn", vim.api.nvim_get_hl(0, { name = "YtProgress" }).link)
	end)

	it("has the keys of each list", function()
		ui.open()
		h.ok(keys("results")["<CR>"] and keys("results").D and keys("results").A and keys("results").s)
		for _, name in ipairs({ "results", "queue", "videos", "audio" }) do
			h.eq(nil, keys(name)["/"], "/ searches the text of " .. name .. ", as in any buffer")
		end
		h.ok(keys("queue").x and keys("queue").r)
		h.ok(keys("feeds")["<CR>"] and keys("feeds").D and keys("feeds").A and keys("feeds").R, "feeds")
		for _, name in ipairs({ "videos", "audio" }) do
			h.ok(keys(name)["<CR>"] and keys(name).x and keys(name).R, name)
		end
		h.eq(nil, keys("results").d, "d is left to Neovim")
		local prompt_keys = {}
		for _, map in ipairs(vim.api.nvim_buf_get_keymap(pane("prompt").buf, "i")) do
			prompt_keys[map.lhs] = true
		end
		h.eq(nil, prompt_keys["<C-D>"], "Ctrl-d is left to Neovim")
	end)
end)

describe("empty lists", function()
	it("show their note through the cursor line highlight", function()
		fresh()
		ui.open()
		for _, name in ipairs({ "queue", "feeds", "videos", "audio" }) do
			local found
			for _, extmark in ipairs(vim.api.nvim_buf_get_extmarks(pane(name).buf, -1, 0, -1, { details = true })) do
				if extmark[4].virt_text_pos == "overlay" then
					found = extmark[4]
				end
			end
			h.ok(found, name .. " has a note")
			h.eq("combine", found.hl_mode, name)
		end
	end)
end)

describe("the lists", function()
	it("start their titles at the same column, after the length, the progress or the size", function()
		fresh()
		vim.env.YT_STUB_DELAY = "0.8"
		h.touch(vim.fs.joinpath(config.options.download_dir, "2026", "12", "01", "Talk [zzzzzzzzzz9].mp4"))
		ui.open()
		ui.actions.toggle_preview()
		type_query("git rebase")
		ui.actions.download()
		h.wait(function()
			require("yt.queue").tick()
			return (require("yt.queue").items[1] or {}).percent ~= nil
		end, "the progress")
		ui.render()
		for _, line in ipairs({ lines("results")[1], lines("queue")[1], lines("videos")[2] }) do
			h.eq(" ", line:sub(1, 1), "a margin before the column: " .. line)
			h.eq(" ", line:sub(9, 9), line)
			h.ok(line:sub(10, 10):match("%S"), line)
		end
		require("yt.queue").remove("aaaaaaaaaa1")
	end)
end)

describe("cutting a title", function()
	it("leaves a short title alone, and ends a long one with ...", function()
		h.eq("short", ui._fit("short", 10))
		h.eq("abcdefg...", ui._fit("abcdefghijklmnop", 10))
		h.eq("...", ui._fit("abcdefghijklmnop", 3))
	end)

	it("leaves out emoji, which terminals draw in different widths", function()
		h.eq("ab cd", ui._fit("ab \u{1F635}\u{200D}\u{1F4AB} cd", 30))
		h.eq("Love it", ui._fit("Love \u{2764}\u{FE0F} it \u{1F44D}\u{1F3FD}", 30))
		h.eq("plain", ui._fit("plain", 30))
	end)

	it("counts the cells of wide characters", function()
		-- Ten characters of Japanese, each two cells wide.
		local wide = table.concat(vim.tbl_map(vim.fn.nr2char, { 0x65E5, 0x672C, 0x8A9E, 0x306E, 0x30BF, 0x30A4, 0x30C8, 0x30EB, 0x3067, 0x3059 }))
		local cut = ui._fit(wide, 9)
		h.ok(vim.fn.strdisplaywidth(cut) <= 9, cut)
		h.eq("...", cut:sub(-3))
	end)

	it("counts the cells the terminal draws, where Neovim counts fewer", function()
		-- Neovim counts this in 7 cells and wcwidth in 10, so it is followed by the 3 cells
		-- Neovim is short of and a character of ambiguous width.
		local title = "नमस्ते दुनिया"
		h.eq(title .. "   ·", ui._fit(title, 20))
		local cut = ui._fit(title, 8)
		h.ok(vim.fn.strdisplaywidth(cut) <= 8, cut)
		h.eq("...", cut:sub(-3))
	end)
end)

describe("keys from the options", function()
	it("are mapped, shown in the window bar, and leave out what is turned off", function()
		fresh()
		h.setup({ keys = { results = { download = "X" }, downloads = { remove = { "y" } }, library = { delete = false } } })
		ui.open()
		h.ok(keys("results").X and not keys("results").D, "X downloads instead of D")
		h.ok(winbar("results"):find("X download", 1, true), winbar("results"))
		h.ok(keys("queue").y and not keys("queue").x and not keys("queue").d, "the list of keys is replaced")
		h.eq(nil, keys("videos").x)
		h.eq(nil, keys("audio").x)
		h.eq(nil, winbar("videos"):find("delete", 1, true))
	end)
end)

describe("searching", function()
	before_each(fresh)

	it("lists the results with the status first, then the length", function()
		ui.open()
		type_query("git rebase")
		h.eq({
			"   12:34 Git rebase explained",
			"         Only an uploader",
			"    live A live stream",
		}, lines("results"))
		h.ok(winbar("results"):find("Results  3", 1, true))
	end)

	it("shows the error when the search fails, and tries again on Enter", function()
		vim.env.YT_STUB_FAIL = "Sign in to confirm you are not a bot"
		ui.open()
		type_query("git rebase")
		h.eq({ "ERROR: [youtube] Sign in to confirm you are not a bot" }, lines("results"))
		vim.env.YT_STUB_FAIL = nil
		ui.actions.focus("prompt")
		type_query("git rebase")
		h.eq(3, #lines("results"), "the same query is searched again after a failure")
	end)

	it("goes back to the results with Enter in the prompt, like Enter after / in a buffer", function()
		ui.open()
		type_query("git rebase")
		h.eq(pane("results").win, vim.api.nvim_get_current_win(), "back in the results after the search")
		ui.actions.focus("prompt")
		ui.actions.submit()
		h.eq(pane("results").win, vim.api.nvim_get_current_win(), "back in the results with the same query")
		h.eq(1, #h.read_lines(vim.env.YT_STUB_CALLS), "the same query is not searched again")
		h.eq(0, #h.read_lines(vim.env.YT_STUB_PLAYED), "Enter in the prompt plays nothing")
	end)

	it("puts the query back and goes to the results with Esc in the prompt", function()
		ui.open()
		type_query("git rebase")
		ui.actions.focus("prompt")
		vim.api.nvim_buf_set_lines(pane("prompt").buf, 0, -1, false, { "half typed" })
		ui.actions.cancel_search()
		h.eq({ "git rebase" }, lines("prompt"))
		h.eq(pane("results").win, vim.api.nvim_get_current_win())
		h.eq(1, #h.read_lines(vim.env.YT_STUB_CALLS))
	end)

	it("plays the result under the cursor with Enter in the results, and stays open", function()
		ui.open()
		type_query("git rebase")
		ui.actions.move(1)
		h.eq(2, ui.state.selected)
		h.eq(2, vim.api.nvim_win_get_cursor(pane("results").win)[1])
		vim.api.nvim_set_current_win(pane("results").win)
		vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
		h.wait(function()
			return #h.read_lines(vim.env.YT_STUB_PLAYED) == 1
		end, "mpv to be started")
		h.eq({ "https://www.youtube.com/watch?v=bbbbbbbbbb2" }, h.read_lines(vim.env.YT_STUB_PLAYED))
		h.eq(true, ui.is_open())
		h.eq(ui._view().tab, vim.api.nvim_get_current_tabpage(), "the view is still the current tab")
	end)

	it("closes after playing when close_on_play is on", function()
		config.options.close_on_play = true
		ui.open()
		type_query("git rebase")
		ui.actions.play(ui.state.results[1])
		h.wait(function()
			return #h.read_lines(vim.env.YT_STUB_PLAYED) == 1
		end, "mpv to be started")
		h.eq(false, ui.is_open())
	end)

	it("selects the result under the cursor in the results", function()
		ui.open()
		type_query("git rebase")
		vim.api.nvim_set_current_win(pane("results").win)
		vim.api.nvim_win_set_cursor(pane("results").win, { 3, 0 })
		vim.api.nvim_exec_autocmds("CursorMoved", { buffer = pane("results").buf })
		h.eq(3, ui.state.selected)
		h.eq("ccccccccc_3", ui.current().id)
	end)

	it("adds the next page to the end of the results with r, and keeps the cursor", function()
		ui.open()
		type_query("git rebase")
		vim.cmd("stopinsert")
		vim.api.nvim_set_current_win(pane("results").win)
		vim.api.nvim_win_set_cursor(pane("results").win, { 2, 0 })
		vim.api.nvim_feedkeys("r", "x", false)
		h.wait(function()
			return #lines("results") > 3
		end, "the next page")
		-- The page holds places 4 to 8. The video at place 4 is already in the list and is left out.
		h.eq(7, #lines("results"))
		h.eq("   12:34 Git rebase explained", lines("results")[1])
		h.eq("    5:00 More result 5", lines("results")[4])
		h.eq("    8:00 More result 8", lines("results")[7])
		h.eq(2, vim.api.nvim_win_get_cursor(pane("results").win)[1])
		h.ok(winbar("results"):find("Results  7", 1, true))
		h.ok(h.read_lines(vim.env.YT_STUB_CALLS)[2]:find("--playlist-items 4-8", 1, true))

		ui.close()
		ui.state = { query = nil, results = {}, selected = 1, searching = false, message = nil, loaded_last = false }
		ui.open()
		h.eq(7, #lines("results"), "the longer list is saved too")
	end)

	it("says so when there are no more results", function()
		ui.open()
		type_query("git rebase")
		vim.env.YT_STUB_NO_MORE = "1"
		ui.actions.more()
		h.wait(function()
			return not ui.state.loading_more
		end, "the next page")
		h.eq(3, #lines("results"))
		h.eq({ "No more results for git rebase" }, h.notes)
	end)

	it("searches again when the query changes", function()
		ui.open()
		type_query("git rebase")
		type_query("git bisect")
		h.eq("git bisect", ui.state.query)
		h.eq(2, #h.read_lines(vim.env.YT_STUB_CALLS))
		h.eq(0, #h.read_lines(vim.env.YT_STUB_PLAYED))
	end)

	it("shows the same search when opened again, and after a restart", function()
		ui.open()
		type_query("git rebase")
		ui.close()
		ui.open()
		h.eq({ "git rebase" }, lines("prompt"))
		h.eq(3, #lines("results"))
		ui.close()

		ui.state = { query = nil, results = {}, selected = 1, searching = false, message = nil, loaded_last = false }
		ui.open()
		h.eq({ "git rebase" }, lines("prompt"))
		h.eq(3, #lines("results"))
	end)
end)

describe("downloads", function()
	before_each(fresh)

	it("start with D in the results, show in the downloads, and end up in the library under today", function()
		-- Progress is read once a second, so the download takes longer than that.
		vim.env.YT_STUB_DELAY = "0.8"
		ui.open()
		-- Without the thumbnail, the downloads are wide enough for a title and its progress.
		ui.actions.toggle_preview()
		type_query("git rebase")
		vim.cmd("stopinsert")
		vim.api.nvim_set_current_win(pane("results").win)
		vim.api.nvim_feedkeys("D", "x", false)
		h.ok(lines("queue")[1]:match("^%s*%d+%% Git rebase explained$"), lines("queue")[1])
		h.eq("YtDownloading", title_colour("queue", 1), "a download is yellow")
		h.eq("YtDownloading", title_colour("results", 1), "and so is its result")
		h.eq("   12:34 Git rebase explained", lines("results")[1], "the progress shows in the downloads only")
		h.ok(winbar("queue"):find("Downloads  1", 1, true))
		h.wait(function()
			for _, extmark in ipairs(vim.api.nvim_buf_get_extmarks(pane("queue").buf, -1, 0, -1, { details = true })) do
				local details = extmark[4]
				if details.virt_text_pos == "right_align" then
					h.eq("YtProgress", details.virt_text[1][2])
					h.eq("combine", details.hl_mode, "the progress takes the cursor line highlight")
					return details.virt_text[1][1]:find("of 12.00MiB", 1, true) ~= nil
				end
			end
		end, "the progress beside the download")

		h.wait(function()
			return #lines("videos") == 2
		end, "the library to list the download")
		h.eq({ " " .. os.date("%Y-%m-%d"), "      0M Stub title" }, lines("videos"))
		h.eq({ "" }, lines("audio"), "a video is not listed with the audio")
		h.eq("YtSaved", title_colour("results", 1), "a downloaded result is green")
		h.eq({ "" }, lines("queue"))
	end)

	it("in a narrow pane cut the title with ... and leave the progress out", function()
		vim.env.YT_STUB_DELAY = "0.8"
		ui.open()
		type_query("git rebase")
		-- The downloads take the whole width, so a window beside them makes them narrow.
		vim.api.nvim_win_call(pane("queue").win, function()
			vim.cmd("rightbelow vnew")
		end)
		vim.api.nvim_win_set_width(pane("queue").win, 24)
		ui.actions.download()
		h.wait(function()
			require("yt.queue").tick()
			return (require("yt.queue").items[1] or {}).detail ~= nil
		end, "the progress")
		ui.render()
		local line = lines("queue")[1]
		-- A 24 cell pane leaves 15 cells for the title after the margin, the column and its space.
		h.ok(line:match("^%s*%d+%% Git rebase e%.%.%.$"), line)
		h.ok(vim.fn.strdisplaywidth(line) <= 24, "the line fits the pane")
		for _, extmark in ipairs(vim.api.nvim_buf_get_extmarks(pane("queue").buf, -1, 0, -1, { details = true })) do
			h.eq(nil, extmark[4].virt_text_pos == "right_align" or nil, "no progress beside the title")
		end
		require("yt.queue").remove("aaaaaaaaaa1")
	end)

	it("waiting for their turn say so", function()
		vim.env.YT_STUB_DELAY = "0.5"
		ui.open()
		type_query("git rebase")
		ui.actions.download()
		ui.actions.move(1)
		ui.actions.download()
		h.eq("         Only an uploader", lines("queue")[2])
		h.eq("YtQueued", title_colour("queue", 2), "a waiting download is dimmed")
		h.eq("YtQueued", title_colour("results", 2))
		require("yt.queue").remove("aaaaaaaaaa1")
		require("yt.queue").remove("bbbbbbbbbb2")
	end)

	it("in the library play from the file", function()
		local path = h.touch(vim.fs.joinpath(config.options.download_dir, "2026", "12", "01", "Talk [aaaaaaaaaa1].mp4"))
		ui.open()
		h.eq({ " 2026-12-01", "      0M Talk" }, lines("videos"))
		vim.api.nvim_set_current_win(pane("videos").win)
		vim.api.nvim_win_set_cursor(pane("videos").win, { 2, 0 })
		ui.actions.play()
		h.wait(function()
			return #h.read_lines(vim.env.YT_STUB_PLAYED) == 1
		end, "mpv to be started")
		h.eq({ path }, h.read_lines(vim.env.YT_STUB_PLAYED))
		h.eq(true, ui.is_open(), "the view stays open")
	end)

	it("in the library are deleted once confirmed", function()
		local path = h.touch(vim.fs.joinpath(config.options.download_dir, "2026", "12", "01", "Talk [aaaaaaaaaa1].mp4"))
		ui.open()
		vim.api.nvim_set_current_win(pane("videos").win)
		vim.api.nvim_win_set_cursor(pane("videos").win, { 2, 0 })
		local confirm = vim.fn.confirm
		vim.fn.confirm = function()
			return 2
		end
		ui.actions.delete()
		h.ok(h.exists(path), "kept when not confirmed")
		vim.fn.confirm = function()
			return 1
		end
		ui.actions.delete()
		vim.fn.confirm = confirm
		h.eq(false, h.exists(path))
		h.eq({}, library.scan())
	end)

	it("that fail show why under their line", function()
		ui.open()
		type_query("git rebase")
		vim.env.YT_STUB_FAIL = "Video unavailable"
		ui.actions.download()
		h.wait(function()
			return title_colour("queue", 1) == "YtFailed"
		end, "the failure")
		local virt_lines
		for _, extmark in ipairs(vim.api.nvim_buf_get_extmarks(pane("queue").buf, -1, 0, -1, { details = true })) do
			virt_lines = virt_lines or extmark[4].virt_lines
		end
		h.eq("         ERROR: [youtube] Video unavailable", virt_lines[1][1][1])
	end)
end)

describe("audio", function()
	before_each(fresh)

	it("starts with A in the results, is marked in the downloads, and ends up in the audio half", function()
		vim.env.YT_STUB_DELAY = "0.3"
		ui.open()
		type_query("git rebase")
		vim.cmd("stopinsert")
		vim.api.nvim_set_current_win(pane("results").win)
		vim.api.nvim_feedkeys("A", "x", false)
		h.ok(lines("queue")[1]:match("^%s*%d*%%? audio Git rebase explained$"), lines("queue")[1])
		h.eq("YtDownloading", title_colour("results", 1), "the result shows its audio download")
		h.wait(function()
			return #lines("audio") == 2
		end, "the audio half to list the download")
		h.eq({ " " .. os.date("%Y-%m-%d"), "      0M Stub title" }, lines("audio"))
		h.eq({ "" }, lines("videos"), "the audio is not listed with the videos")
		h.eq("YtSaved", title_colour("results", 1), "a result with its audio on disk is green")
		local path = vim.fs.joinpath(library.target_dir(os.time(), "audio"), "Stub title [aaaaaaaaaa1].opus")
		h.ok(h.exists(path), path)
		h.ok(h.read_lines(vim.env.YT_STUB_CALLS)[2]:find("-f bestaudio -x --audio-format opus", 1, true), "the audio options are passed on")
	end)

	it("is listed only once its download has ended", function()
		vim.env.YT_STUB_DELAY = "0.5"
		ui.open()
		type_query("git rebase")
		ui.actions.download_audio()
		-- yt-dlp writes the stream it downloaded first, and moves the audio out of it at the end.
		local item = require("yt.queue").find("aaaaaaaaaa1", "audio")
		h.touch(vim.fs.joinpath(item.dir, "Stub title [aaaaaaaaaa1].webm"))
		ui.render()
		h.eq({ "" }, lines("audio"), "the file of a running download is not listed")
		h.eq("YtDownloading", title_colour("results", 1))
		require("yt.queue").remove("aaaaaaaaaa1", "audio")
	end)

	it("and the video of the same result download side by side", function()
		vim.env.YT_STUB_DELAY = "0.3"
		ui.open()
		type_query("git rebase")
		ui.actions.download()
		ui.actions.download_audio()
		h.eq(2, #lines("queue"))
		h.wait(function()
			return #lines("videos") == 2 and #lines("audio") == 2
		end, "both downloads")
	end)

	it("in the audio half plays from the file, and is deleted once confirmed", function()
		local path = h.touch(vim.fs.joinpath(config.options.audio_dir, "2026", "12", "01", "Song [aaaaaaaaaa1].m4a"))
		h.touch(vim.fs.joinpath(config.options.download_dir, "2026", "12", "01", "Song [aaaaaaaaaa1].mp4"))
		ui.open()
		h.eq({ " 2026-12-01", "      0M Song" }, lines("audio"))
		vim.api.nvim_set_current_win(pane("audio").win)
		vim.api.nvim_win_set_cursor(pane("audio").win, { 2, 0 })
		ui.actions.play()
		h.wait(function()
			return #h.read_lines(vim.env.YT_STUB_PLAYED) == 1
		end, "mpv to be started")
		local picture = require("yt.thumbnail").path("aaaaaaaaaa1")
		h.eq({ ("--force-window=immediate --cover-art-file=%s %s"):format(picture, path) }, h.read_lines(vim.env.YT_STUB_PLAYED), "the audio plays in a window with its thumbnail, not the video of the same id")

		local confirm = vim.fn.confirm
		vim.fn.confirm = function()
			return 1
		end
		vim.api.nvim_feedkeys("x", "x", false)
		vim.fn.confirm = confirm
		h.eq(false, h.exists(path))
		h.eq({ "" }, lines("audio"))
		h.eq(2, #lines("videos"), "the video of the same id stays")
	end)
end)

describe("the RSS feeds", function()
	before_each(function()
		fresh()
		config.setup(vim.tbl_extend("force", config.options, { feeds = { "@stub" } }))
	end)

	local function feeds_shown()
		h.wait(function()
			return #require("yt.feeds").state.items == 2 and #lines("feeds") == 4
		end, "the feeds")
	end

	it("list the videos of the channels, newest first, under the day each came out", function()
		ui.open()
		feeds_shown()
		local feeds = require("yt.feeds")
		local newer_day = feeds.day("2026-12-04T10:00:00+00:00")
		local older_day = feeds.day("2026-11-20T08:30:00+00:00")
		local shown = lines("feeds")
		h.eq(" " .. newer_day, shown[1])
		h.eq(" Stub channel  Rebasing & merging \u{2013} part 2", shown[2])
		h.eq(" " .. older_day, shown[3])
		h.ok(shown[4]:find("An older video", 1, true), shown[4])
		h.ok(winbar("feeds"):find("RSS  2", 1, true))
	end)

	it("put a new video under its own day, and keep the cursor on the video it was on", function()
		ui.open()
		feeds_shown()
		vim.api.nvim_set_current_win(pane("feeds").win)
		vim.api.nvim_win_set_cursor(pane("feeds").win, { 4, 0 })
		local dir = vim.fn.tempname()
		vim.fn.mkdir(dir, "p")
		local feed = vim.fs.joinpath(dir, "feed.xml")
		local text = table.concat(h.read_lines(vim.env.YT_STUB_FEED), "\n")
		local today = os.date("!%Y-%m-%dT%H:%M:%S+00:00")
		local new_entry = "<entry><yt:videoId>feedvideo03</yt:videoId><title>Brand new</title><published>" .. today .. "</published></entry>"
		local file = assert(io.open(feed, "w"))
		file:write((text:gsub("<entry>", new_entry .. "<entry>", 1)))
		file:close()
		vim.env.YT_STUB_FEED = feed
		vim.api.nvim_feedkeys("R", "x", false)
		h.wait(function()
			return #require("yt.feeds").state.items == 3
		end, "the new video")
		local shown = lines("feeds")
		h.eq(" " .. os.date("%Y-%m-%d"), shown[1], "today's videos come first, under today")
		h.ok(shown[2]:find("Brand new", 1, true), shown[2])
		h.eq(shown[2]:find("Brand new", 1, true), shown[4]:find("Rebasing", 1, true), "the titles line up, with or without a channel")
		h.ok(vim.api.nvim_get_current_line():find("An older video", 1, true), "the cursor stays on its video")
	end)

	it("are fetched again by themselves while the view is open", function()
		config.options.feeds_refresh = 0.01
		ui.open()
		feeds_shown()
		local fetches = #h.read_lines(vim.env.YT_STUB_CURL_LOG)
		h.wait(function()
			return #h.read_lines(vim.env.YT_STUB_CURL_LOG) > fetches
		end, "a second fetch")
	end)

	it("download a video with D, and mark it in the list", function()
		ui.open()
		feeds_shown()
		vim.api.nvim_set_current_win(pane("feeds").win)
		vim.api.nvim_win_set_cursor(pane("feeds").win, { 2, 0 })
		vim.api.nvim_feedkeys("D", "x", false)
		h.eq("feedvideo01", require("yt.queue").items[1].id)
		local line = lines("feeds")[2]
		local title_at = line:find("Rebasing", 1, true) - 1
		local coloured
		for _, extmark in ipairs(vim.api.nvim_buf_get_extmarks(pane("feeds").buf, -1, { 1, title_at }, { 1, title_at }, { details = true })) do
			coloured = coloured or (extmark[3] == title_at and extmark[4].hl_group)
		end
		h.ok(coloured == "YtQueued" or coloured == "YtDownloading", "the title takes the colour of its download")
	end)
end)

describe("following a channel", function()
	before_each(function()
		local dir = fresh()
		local path = vim.fs.joinpath(dir, "feeds.lua")
		local file = assert(io.open(path, "w"))
		file:write("return {\n}\n")
		file:close()
		config.options.feeds_file = path
	end)

	it("adds the channel of a result with + once confirmed, and takes it out with X once confirmed", function()
		local feeds = require("yt.feeds")
		ui.open()
		type_query("git rebase")
		vim.api.nvim_set_current_win(pane("results").win)
		vim.api.nvim_win_set_cursor(pane("results").win, { 1, 0 })
		local confirm, asked = vim.fn.confirm, nil
		vim.fn.confirm = function(question)
			asked = question
			return 2
		end
		vim.api.nvim_feedkeys("+", "x", false)
		h.eq("Add A channel to the feeds?", asked)
		h.eq({}, feeds.channels({}), "nothing is added without a yes")
		vim.fn.confirm = function()
			return 1
		end
		vim.api.nvim_feedkeys("+", "x", false)
		h.eq({ { source = "https://www.youtube.com/feeds/videos.xml?playlist_id=UULFachannel", name = "A channel" } }, feeds.channels({}), "the feed of its long uploads, without the Shorts")
		h.wait(function()
			return #feeds.state.items == 2 and not feeds.state.fetching
		end, "the feeds of the new channel")
		vim.api.nvim_set_current_win(pane("feeds").win)
		vim.api.nvim_win_set_cursor(pane("feeds").win, { 2, 0 })
		vim.api.nvim_feedkeys("X", "x", false)
		vim.fn.confirm = confirm
		h.eq({}, feeds.channels({}), "the channel is gone from the feeds file")
	end)
end)
