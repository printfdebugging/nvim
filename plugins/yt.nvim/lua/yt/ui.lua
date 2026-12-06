-- The view: a tab of its own. From the top, it holds the download queue with the RSS feeds on its
-- right, the library, the results and a one line search prompt. The library is split in two halves: the downloaded videos on the
-- left and the downloaded audio on the right. The thumbnail of the selected video takes the right
-- half of the results, and p shows or hides it. They are ordinary windows, so the cursor moves
-- between them the way it moves between any splits, and each list has keys of its own.

local config = require("yt.config")
local feeds = require("yt.feeds")
local image = require("yt.image")
local library = require("yt.library")
local queue = require("yt.queue")
local thumbnail = require("yt.thumbnail")
local ytdlp = require("yt.ytdlp")

local M = {}

local namespace = vim.api.nvim_create_namespace("yt")

-- What the view shows. It outlives the view, so opening it again shows the same search. query is
-- the query the results belong to, and selected is the index of the selected result.
-- show_preview is whether the thumbnail is shown. It stays nil until the view first opens, and is
-- read then from the choice saved in the last session.
M.actions = {}

M.state = { query = nil, results = {}, selected = 1, searching = false, loading_more = false, message = nil, loaded_last = false, show_preview = nil }

-- The open view, or nil: its tab, each pane as { win, buf }, what each line of the queue stands
-- for, and the two halves of the library as shelves.
local view = nil

-- The panes Tab moves through, in order.
M.focus_order = { "queue", "feeds", "videos", "audio", "results", "prompt" }

-- The two halves of the library, from left to right, and the kind of download each lists.
local shelf_names = { "videos", "audio" }
local shelf_kinds = { videos = "video", audio = "audio" }

local titles = { preview = "Preview", results = "Results", prompt = "Search", queue = "Downloads", feeds = "RSS", videos = "Videos", audio = "Audio" }

-- What each action is called in the window bar of its pane, in the order the bar lists them.
local hint_order = {
	results = {
		{ "results", "play", "play" },
		{ "results", "download", "download" },
		{ "results", "download_audio", "audio" },
		{ "results", "more", "more" },
		{ "results", "add_channel", "follow" },
		{ "lists", "search", "search" },
		{ "lists", "toggle_preview", "preview" },
	},
	prompt = { { "prompt", "submit", "search" }, { "prompt", "cancel", "back" }, { "prompt", "next", "next" }, { "prompt", "previous", "previous" } },
	queue = { { "downloads", "remove", "remove" }, { "downloads", "retry", "retry" }, { "lists", "search", "search" } },
	feeds = {
		{ "feeds", "play", "play" },
		{ "feeds", "download", "download" },
		{ "feeds", "download_audio", "audio" },
		{ "feeds", "reload", "reload" },
		{ "feeds", "remove_channel", "unfollow" },
		{ "lists", "search", "search" },
	},
	videos = { { "library", "play", "play" }, { "library", "delete", "delete" }, { "library", "reload", "reload" }, { "lists", "search", "search" } },
	preview = {},
}
hint_order.audio = hint_order.videos

-- The keys of a pane, as its window bar shows them: the first key of each action and its name.
local function hint(name)
	local parts = {}
	for _, entry in ipairs(hint_order[name]) do
		local first = config.key_list(config.options.keys[entry[1]][entry[2]])[1]
		if first then
			parts[#parts + 1] = first .. " " .. entry[3]
		end
	end
	return table.concat(parts, "  ")
end

-- Every line of a list starts with one empty cell, so nothing touches the edge of the window.
local margin = " "

-- After the margin, every list has a column of this many cells: the length of a result, how far a
-- download has got, or the size of a video on disk. The titles of all three lists start one cell
-- after it, so they line up.
local column = 7

-- Where the column starts and where the title starts, counted from zero, in bytes and in cells
-- alike, since both the margin and the column are plain spaces and digits.
local column_start = #margin
local title_start = #margin + column + 1

-- Returns a line of a list: the margin, the text of the column, and the title.
local function list_line(left, title)
	return margin .. ("%" .. column .. "s %s"):format(left, title)
end

-- Neovim counts the cells of a title by its letters as they are seen, so "का" or "स्त" take one
-- cell. A terminal such as st, and tmux too, counts each code point with wcwidth instead, and
-- draws them in two. The terminal then runs past the end of the pane, over the separator and the
-- pane beside it. wcwidth gives the cells as the terminal counts them, where the C library has it.
local wcwidth = (function()
	local ok, ffi = pcall(require, "ffi")
	if not ok then
		return nil
	end
	pcall(ffi.cdef, "int wcwidth(int c);")
	local found, fn = pcall(function()
		return ffi.C.wcwidth
	end)
	return found and fn or nil
end)()

-- The cells the terminal takes to draw a text.
local function terminal_cells(text)
	if not wcwidth then
		return vim.fn.strdisplaywidth(text)
	end
	local cells = 0
	for _, code in ipairs(vim.fn.str2list(text)) do
		local width = wcwidth(code)
		cells = cells + (width < 0 and 1 or width)
	end
	return cells
end

-- A text the terminal draws wider than Neovim counts it is followed by the cells Neovim is short
-- of, as spaces, so that Neovim counts it as wide as the terminal draws it, and then by a
-- character of ambiguous width. Neovim moves the cursor to its place again after printing such a
-- character, so what follows on the line starts where Neovim means it to. The spaces it prints
-- next cover the character.
local function steady(text)
	local short = terminal_cells(text) - vim.fn.strdisplaywidth(text)
	if short <= 0 then
		return text
	end
	return text .. (" "):rep(short) .. "·"
end

-- The code points of emoji, and of the characters that join them or choose how they look. Each
-- terminal draws them in its own number of cells, and Neovim counts them its own way too, so a line
-- with an emoji can run over the separator and the thumbnail beside it.
local emoji_ranges = {
	{ 0x200D, 0x200D }, -- zero width joiner
	{ 0x20E3, 0x20E3 }, -- keycap
	{ 0x2600, 0x27BF }, -- symbols and dingbats
	{ 0x2B00, 0x2BFF }, -- arrows and stars
	{ 0xFE0E, 0xFE0F }, -- text and emoji presentation
	{ 0x1F000, 0x1FAFF }, -- emoji, with the skin tones
	{ 0xE0020, 0xE007F }, -- tags of flags
}

local function is_emoji(code)
	for _, range in ipairs(emoji_ranges) do
		if code >= range[1] and code <= range[2] then
			return true
		end
	end
	return false
end

-- Returns a text without its emoji, with the spaces they leave behind made one.
local function without_emoji(text)
	local kept = {}
	for _, code in ipairs(vim.fn.str2list(text)) do
		if not is_emoji(code) then
			kept[#kept + 1] = code
		end
	end
	if #kept == #vim.fn.str2list(text) then
		return text
	end
	return vim.trim((vim.fn.list2str(kept):gsub("  +", " ")))
end

-- Cuts a text to at most the given number of cells, ending it with "..." when it is cut. Emoji are
-- left out. The cells are counted as the terminal draws them, and a text it draws wider than Neovim
-- counts it keeps a cell for the character steady() puts after it.
local function fit(text, cells)
	text = without_emoji(text)
	if terminal_cells(text) ~= vim.fn.strdisplaywidth(text) then
		cells = cells - 1
	end
	if terminal_cells(text) <= cells then
		return steady(text)
	end
	if cells <= 3 then
		return ("."):rep(math.max(cells, 0))
	end
	local kept = {}
	local used = 0
	for _, char in ipairs(vim.fn.split(text, "\\zs")) do
		local width = terminal_cells(char)
		if used + width > cells - 3 then
			break
		end
		kept[#kept + 1] = char
		used = used + width
	end
	return steady(table.concat(kept)) .. "..."
end

M._fit = fit

local function set_highlights()
	local links = {
		YtTitle = "Title",
		YtHint = "Comment",
		YtPromptPrefix = "Identifier",
		YtDim = "Comment",
		YtSaved = "DiagnosticOk",
		YtDownloading = "DiagnosticWarn",
		YtQueued = "Comment",
		YtProgress = "DiagnosticWarn",
		YtFailed = "DiagnosticError",
		YtDay = "Title",
		YtChannel = "YtDim",
	}
	for name, target in pairs(links) do
		vim.api.nvim_set_hl(0, name, { link = target, default = true })
	end
end

local function valid_win(win)
	return win ~= nil and vim.api.nvim_win_is_valid(win)
end

local function set_lines(buf, lines)
	vim.bo[buf].modifiable = true
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modifiable = false
end

local function escape(text)
	return (text:gsub("%%", "%%%%"))
end

-- Each pane carries its title and its keys in its window bar.
local function set_title(name, count)
	local text = titles[name]
	if count and count > 0 then
		text = ("%s  %d"):format(text, count)
	end
	-- A narrow pane cuts the keys rather than the title, from the point %< marks.
	vim.wo[view.panes[name].win].winbar = ("%%#YtTitle# %s %%*%%<%%=%%#YtHint#%s "):format(escape(text), escape(hint(name)))
end

-- Returns the name of the pane a window shows, if it is one.
local function pane_of(win)
	if not view then
		return nil
	end
	for name, pane in pairs(view.panes) do
		if pane.win == win then
			return name
		end
	end
end

-- The download a line of the queue stands for.
local function queue_item(line)
	local entry = view.queue_lines[line]
	return entry and queue.find(entry.id, entry.kind)
end

-- The thing the preview shows: the line under the cursor in the queue or the library when the
-- cursor is there, and the selected result otherwise.
local function current()
	if not view then
		return nil
	end
	local name = pane_of(vim.api.nvim_get_current_win())
	if name == "queue" then
		return queue_item(vim.api.nvim_win_get_cursor(view.panes.queue.win)[1])
	elseif shelf_kinds[name] then
		return view.shelves[name].lines[vim.api.nvim_win_get_cursor(view.panes[name].win)[1]]
	elseif name == "feeds" then
		return view.feed_lines[vim.api.nvim_win_get_cursor(view.panes.feeds.win)[1]]
	end
	return M.state.results[M.state.selected]
end

M.current = current

-- The ids next to the line under the cursor, which are likely to be shown next.
local function neighbours()
	local ids = {}
	local name = pane_of(vim.api.nvim_get_current_win())
	if shelf_kinds[name] or name == "feeds" then
		local lines = name == "feeds" and view.feed_lines or view.shelves[name].lines
		local line = vim.api.nvim_win_get_cursor(view.panes[name].win)[1]
		for offset = -3, 3 do
			local video = lines[line + offset]
			if video then
				ids[#ids + 1] = video.id
			end
		end
	end
	return ids
end

local function preload(id)
	thumbnail.get(id, function(path)
		if path then
			image.preload(path)
		end
	end)
end

local preview_token = 0

local function draw_preview()
	if not view or not view.panes.preview or not valid_win(view.panes.preview.win) then
		return
	end
	local pane = view.panes.preview
	local target = current()
	if not target then
		image.clear(pane.buf)
		set_lines(pane.buf, {})
		view.preview_id = nil
		return
	end
	if view.preview_id == target.id then
		return
	end
	view.preview_id = target.id
	if not image.available() then
		image.clear(pane.buf)
		set_lines(pane.buf, { "", "No thumbnails: they need snacks.nvim and a terminal with the kitty graphics protocol." })
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, 1, 0, { line_hl_group = "YtDim" })
		return
	end
	local token = preview_token
	thumbnail.get(target.id, function(path)
		if not view or token ~= preview_token or view.preview_id ~= target.id then
			return
		end
		if path then
			image.show(pane.buf, pane.win, path)
		else
			image.clear(pane.buf)
		end
	end)
	for _, id in ipairs(neighbours()) do
		preload(id)
	end
end

-- Shows the thumbnail of the current thing once the cursor has stayed on it for a moment, so moving
-- quickly through a list does not draw every picture on the way.
function M.update_preview()
	if not view then
		return
	end
	preview_token = preview_token + 1
	local token = preview_token
	vim.defer_fn(function()
		if token == preview_token then
			draw_preview()
		end
	end, 30)
end

-- The highlight group of a download in the queue, by its state.
local state_groups = { downloading = "YtDownloading", waiting = "YtQueued", failed = "YtFailed" }

-- Which state a result shows when its video and its audio are both in the queue.
local state_rank = { downloading = 3, waiting = 2, failed = 1 }

-- The highlight group of the title of a result: on disk as a video or as audio, else the state of
-- the download that has got furthest, or nothing for a result that is in none of them.
local function result_group(id)
	if view.shelves.videos.by_id[id] or view.shelves.audio.by_id[id] then
		return "YtSaved"
	end
	local best
	for _, kind in ipairs({ "video", "audio" }) do
		local item = queue.find(id, kind)
		if item and (not best or state_rank[item.state] > state_rank[best.state]) then
			best = item
		end
	end
	return best and state_groups[best.state]
end

local function render_results()
	local buf = view.panes.results.buf
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	local state = M.state
	set_title("results", #state.results)
	if state.searching then
		set_lines(buf, { "Searching for " .. state.query .. " ..." })
		vim.api.nvim_buf_set_extmark(buf, namespace, 0, 0, { line_hl_group = "YtDim" })
		return
	end
	if state.message then
		set_lines(buf, { state.message })
		vim.api.nvim_buf_set_extmark(buf, namespace, 0, 0, { line_hl_group = "YtFailed" })
		return
	end

	-- With the cursor in the results, the line under it is the selected result, whatever moved it.
	local win = view.panes.results.win
	if vim.api.nvim_get_current_win() == win and #state.results > 0 then
		state.selected = math.min(vim.api.nvim_win_get_cursor(win)[1], #state.results)
	end

	local lines, groups = {}, {}
	local room = vim.api.nvim_win_get_width(win) - title_start
	for index, result in ipairs(state.results) do
		local duration = result.live and "live" or library.format_duration(result.duration)
		groups[index] = result_group(result.id)
		lines[index] = list_line(duration, fit(result.title, room))
	end
	set_lines(buf, lines)
	for index = 1, #lines do
		vim.api.nvim_buf_set_extmark(buf, namespace, index - 1, column_start, { end_col = title_start - 1, hl_group = "YtDim" })
		if groups[index] then
			vim.api.nvim_buf_set_extmark(buf, namespace, index - 1, title_start, { end_col = #lines[index], hl_group = groups[index] })
		end
	end
	if #state.results > 0 then
		state.selected = math.max(1, math.min(state.selected, #state.results))
		vim.api.nvim_win_set_cursor(view.panes.results.win, { state.selected, 0 })
	end
end

local function render_prompt_info()
	local buf = view.panes.prompt.buf
	vim.api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
	vim.api.nvim_buf_set_extmark(buf, namespace, 0, 0, {
		virt_text = { { "> ", "YtPromptPrefix" } },
		virt_text_pos = "inline",
		right_gravity = false,
	})
	local info
	if M.state.searching then
		info = "searching"
	elseif M.state.loading_more then
		info = "loading more"
	elseif #M.state.results > 0 then
		info = ("%d/%d"):format(M.state.selected, #M.state.results)
	end
	if info then
		vim.api.nvim_buf_set_extmark(buf, namespace, 0, 0, { virt_text = { { info, "YtDim" } }, virt_text_pos = "right_align" })
	end
end

-- The fewest cells a title keeps beside the progress of its download. In a narrower pane the
-- progress is left out, and the percentage at the start of the line stays.
local least_title = 12

-- The note an empty list shows. It takes the background of the line under it, so the cursor line
-- is highlighted across it.
local function empty_note(text)
	return { virt_text = { { margin .. text, "YtDim" } }, virt_text_pos = "overlay", hl_mode = "combine" }
end

-- The label before the title of an audio download in the queue.
local audio_label = "audio "

local function render_queue()
	local pane = view.panes.queue
	vim.api.nvim_buf_clear_namespace(pane.buf, namespace, 0, -1)
	view.queue_lines = {}
	local width = vim.api.nvim_win_get_width(pane.win)
	local lines, details = {}, {}
	for index, item in ipairs(queue.items) do
		local percent = item.state == "downloading" and ("%d%%"):format(math.floor(item.percent or 0)) or ""
		local label = item.kind == "audio" and audio_label or ""
		-- The title stops one space short of the progress, and is cut with "..." where it would
		-- run into it.
		local room = width - title_start - #label
		local detail = item.state == "downloading" and item.detail ~= "" and item.detail or nil
		if detail and room - vim.fn.strdisplaywidth(detail) - 1 >= least_title then
			room = room - vim.fn.strdisplaywidth(detail) - 1
			details[index] = detail
		end
		lines[index] = list_line(percent, label .. fit(item.title or item.id, room))
		view.queue_lines[index] = { id = item.id, kind = item.kind }
	end
	set_lines(pane.buf, lines)
	for index, item in ipairs(queue.items) do
		local extmark = { end_col = title_start - 1, hl_group = "YtProgress" }
		if details[index] then
			-- The progress takes the background of the line under it, so the cursor line is
			-- highlighted across the whole width.
			extmark.virt_text = { { details[index], "YtProgress" } }
			extmark.virt_text_pos = "right_align"
			extmark.hl_mode = "combine"
		end
		if item.state == "failed" and item.error then
			extmark.virt_lines = { { { (" "):rep(title_start) .. item.error, "YtFailed" } } }
		end
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, index - 1, column_start, extmark)
		local label_end = title_start
		if item.kind == "audio" then
			label_end = title_start + #audio_label
			vim.api.nvim_buf_set_extmark(pane.buf, namespace, index - 1, title_start, { end_col = label_end, hl_group = "YtDim" })
		end
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, index - 1, label_end, { end_col = #lines[index], hl_group = state_groups[item.state] })
	end
	if #lines == 0 then
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, 0, 0, empty_note("Nothing to download"))
	end
	set_title("queue", #queue.items)
end

-- Lists the videos of the RSS feeds, newest first, under the day each was published. A line holds
-- the channel and the title, after the margin. The channel comes before the title, in a column as wide as the
-- widest channel name, but at most a third of the room, so the titles line up. The cursor stays on
-- its video when new videos come in above it.
local function render_feeds()
	local pane = view.panes.feeds
	vim.api.nvim_buf_clear_namespace(pane.buf, namespace, 0, -1)
	local state = feeds.state
	local width = vim.api.nvim_win_get_width(pane.win)
	local under_cursor = view.feed_lines[vim.api.nvim_win_get_cursor(pane.win)[1]]
	view.feed_lines = {}
	local room = width - #margin
	local channel_cells = 0
	for _, item in ipairs(state.items) do
		channel_cells = math.max(channel_cells, terminal_cells(item.channel or ""))
	end
	channel_cells = math.min(channel_cells, math.floor(room / 3))
	-- Where the title starts, in bytes, on each line: after the channel and two spaces.
	local title_starts = {}
	local lines, days, groups, day = {}, {}, {}, nil
	for _, item in ipairs(state.items) do
		local item_day = feeds.day(item.published)
		if item_day ~= day then
			day = item_day
			lines[#lines + 1] = margin .. day
			days[#days + 1] = #lines
		end
		local index = #lines + 1
		local prefix = ""
		if channel_cells > 0 then
			local channel = fit(item.channel or "", channel_cells)
			prefix = channel .. (" "):rep(channel_cells - vim.fn.strdisplaywidth(channel) + 2)
		end
		title_starts[index] = #margin + #prefix
		lines[index] = margin .. prefix .. fit(item.title, room - channel_cells - (channel_cells > 0 and 2 or 0))
		groups[index] = result_group(item.id)
		view.feed_lines[index] = item
	end
	set_lines(pane.buf, lines)
	for _, line in ipairs(days) do
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, line - 1, 0, { line_hl_group = "YtDay" })
	end
	for index in pairs(view.feed_lines) do
		if title_starts[index] > #margin then
			vim.api.nvim_buf_set_extmark(pane.buf, namespace, index - 1, #margin, { end_col = title_starts[index], hl_group = "YtChannel" })
		end
		if groups[index] then
			vim.api.nvim_buf_set_extmark(pane.buf, namespace, index - 1, title_starts[index], { end_col = #lines[index], hl_group = groups[index] })
		end
	end
	if #lines == 0 then
		local note = state.fetching and "Fetching the feeds ..." or #config.options.feeds == 0 and not feeds.file_path() and "No feeds: list channels in the feeds option or feeds_file" or "No videos in the feeds"
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, 0, 0, empty_note(note))
	end
	set_title("feeds", #state.items)
	if under_cursor then
		for line, item in pairs(view.feed_lines) do
			if item.id == under_cursor.id then
				vim.api.nvim_win_set_cursor(pane.win, { line, 0 })
				break
			end
		end
	end
end

-- Fetches the feeds, and lists their videos once all of them have answered. The thumbnails are
-- fetched then too, so moving through the list shows each one at once.
local function fetch_feeds()
	feeds.fetch(function()
		for _, err in ipairs(feeds.state.errors) do
			vim.notify("RSS: " .. err, vim.log.levels.WARN, { title = "yt" })
		end
		if not view then
			return
		end
		for _, item in ipairs(feeds.state.items) do
			thumbnail.get(item.id, function() end)
		end
		render_feeds()
	end)
	if view then
		render_feeds()
	end
end

M.actions.reload_feeds = fetch_feeds

-- Adds the channel of a result to the feeds file once it is confirmed, and fetches the feeds again.
function M.actions.add_channel(target)
	target = target or M.state.results[M.state.selected]
	if not target then
		return
	end
	local name = target.channel ~= "" and target.channel or nil
	if not target.channel_id then
		vim.notify("This result does not say its channel. Search again to add it.", vim.log.levels.INFO, { title = "yt" })
		return
	end
	if vim.fn.confirm("Add " .. (name or target.channel_id) .. " to the feeds?", "&Yes\n&No", 2) ~= 1 then
		return
	end
	local ok, err = feeds.add_channel(target.channel_id, name or target.channel_id)
	if not ok then
		vim.notify((name or target.channel_id) .. ": " .. err, vim.log.levels.WARN, { title = "yt" })
		return
	end
	vim.notify("Added " .. (name or target.channel_id) .. " to the feeds", vim.log.levels.INFO, { title = "yt" })
	fetch_feeds()
end

-- Takes the channel of the video under the cursor in the RSS pane out of the feeds file once it is
-- confirmed, and fetches the feeds again.
function M.actions.remove_channel(item)
	item = item or (view and view.feed_lines[vim.api.nvim_win_get_cursor(view.panes.feeds.win)[1]])
	if not item or not item.source then
		return
	end
	local name = item.channel ~= "" and item.channel or item.source
	if vim.fn.confirm("Remove " .. name .. " from the feeds?", "&Yes\n&No", 2) ~= 1 then
		return
	end
	local ok, err = feeds.remove_channel(item.source)
	if not ok then
		vim.notify(name .. ": " .. err, vim.log.levels.WARN, { title = "yt" })
		return
	end
	vim.notify("Removed " .. name .. " from the feeds", vim.log.levels.INFO, { title = "yt" })
	fetch_feeds()
end

-- Lists one half of the library: the files of its kind, grouped by day.
local function render_shelf(name)
	local pane = view.panes[name]
	local shelf = view.shelves[name]
	vim.api.nvim_buf_clear_namespace(pane.buf, namespace, 0, -1)
	-- The download folder is read here only, and the results take their saved marks from this read.
	-- A download that still runs can have a whole file on disk already, such as the audio before
	-- yt-dlp moves it into a file of its own, so its file is listed once the download has ended.
	shelf.items = {}
	shelf.by_id = {}
	for _, video in ipairs(library.scan(shelf_kinds[name])) do
		local item = queue.find(video.id, shelf_kinds[name])
		if not (item and item.state == "downloading") then
			shelf.items[#shelf.items + 1] = video
			shelf.by_id[video.id] = video
		end
	end
	shelf.lines = {}
	local room = vim.api.nvim_win_get_width(pane.win) - title_start
	local lines, days, day = {}, {}, nil
	for _, video in ipairs(shelf.items) do
		if video.day ~= day then
			day = video.day
			lines[#lines + 1] = margin .. day
			days[#days + 1] = #lines
		end
		lines[#lines + 1] = list_line(library.format_size(video.size), fit(video.title, room))
		shelf.lines[#lines] = video
	end
	set_lines(pane.buf, lines)
	for _, line in ipairs(days) do
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, line - 1, 0, { line_hl_group = "YtDay" })
	end
	for line in pairs(shelf.lines) do
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, line - 1, column_start, { end_col = title_start - 1, hl_group = "YtDim" })
	end
	if #lines == 0 then
		vim.api.nvim_buf_set_extmark(pane.buf, namespace, 0, 0, empty_note(name == "audio" and "No audio yet" or "No videos yet"))
	end
	set_title(name, #shelf.items)
end

local function render_library()
	for _, name in ipairs(shelf_names) do
		render_shelf(name)
	end
end

function M.render()
	if not view then
		return
	end
	render_library()
	render_results()
	render_prompt_info()
	render_queue()
	render_feeds()
	M.update_preview()
end

local function last_search_file()
	return vim.fs.joinpath(config.options.state_dir, "last-search.json")
end

local function save_last_search()
	require("yt.files").write(last_search_file(), vim.json.encode({ query = M.state.query, results = M.state.results }))
end

local function load_last_search()
	if M.state.loaded_last then
		return
	end
	M.state.loaded_last = true
	local file = io.open(last_search_file(), "r")
	if not file then
		return
	end
	local ok, payload = pcall(vim.json.decode, file:read("*a"), { luanil = { object = true, array = true } })
	file:close()
	if ok and type(payload) == "table" and type(payload.results) == "table" and M.state.query == nil then
		M.state.query = payload.query
		M.state.results = payload.results
		M.state.selected = 1
	end
end

local function prompt_text()
	if not view then
		return ""
	end
	local lines = vim.api.nvim_buf_get_lines(view.panes.prompt.buf, 0, -1, false)
	return vim.trim(table.concat(lines, " "))
end

local search_generation = 0

function M.actions.search(query)
	search_generation = search_generation + 1
	local generation = search_generation
	M.state.query, M.state.results, M.state.selected = query, {}, 1
	M.state.searching, M.state.message = true, nil
	M.render()
	ytdlp.search(query, function(results, err)
		if generation ~= search_generation then
			return
		end
		M.state.searching = false
		M.state.results = results or {}
		if err then
			M.state.message = err
		elseif #M.state.results == 0 then
			M.state.message = "Nothing found for " .. query
		end
		save_last_search()
		-- Every thumbnail is fetched and handed to the terminal now, so moving through the results
		-- shows each one at once.
		for _, result in ipairs(M.state.results) do
			preload(result.id)
		end
		if view then
			view.preview_id = nil
		end
		M.render()
	end)
end

-- Fetches the next page of results for the query on screen, and adds the videos that are not in
-- the list yet to its end. The cursor stays where it is.
function M.actions.more()
	local state = M.state
	if not state.query or state.searching or state.loading_more or #state.results == 0 then
		return
	end
	local generation = search_generation
	state.loading_more = true
	render_prompt_info()
	ytdlp.search(state.query, function(results, err)
		state.loading_more = false
		if generation ~= search_generation then
			return
		end
		local known = {}
		for _, result in ipairs(state.results) do
			known[result.id] = true
		end
		local added = 0
		for _, result in ipairs(results or {}) do
			if not known[result.id] then
				known[result.id] = true
				state.results[#state.results + 1] = result
				added = added + 1
				preload(result.id)
			end
		end
		if err then
			vim.notify(err, vim.log.levels.ERROR, { title = "yt" })
		elseif added == 0 then
			vim.notify("No more results for " .. state.query, vim.log.levels.INFO, { title = "yt" })
		end
		save_last_search()
		M.render()
	end, #state.results + 1)
end

-- Enter in the prompt, like Enter after / in a buffer: the cursor goes back to the results, and a
-- query that differs from the one on screen is searched for. A search that found nothing, or
-- failed, is tried again.
function M.actions.submit()
	local query = prompt_text()
	M.actions.focus("results")
	if query ~= "" and not M.state.searching and (query ~= M.state.query or #M.state.results == 0) then
		M.actions.search(query)
	end
end

-- Esc in the prompt, like Esc after / in a buffer: the query goes back to the one on screen, and the
-- cursor goes back to the results.
function M.actions.cancel_search()
	if not view then
		return
	end
	vim.api.nvim_buf_set_lines(view.panes.prompt.buf, 0, -1, false, { M.state.query or "" })
	render_prompt_info()
	M.actions.focus("results")
end

function M.actions.move(step)
	local count = #M.state.results
	if count == 0 or not view then
		return
	end
	M.state.selected = math.max(1, math.min(count, M.state.selected + step))
	vim.api.nvim_win_set_cursor(view.panes.results.win, { M.state.selected, 0 })
	render_prompt_info()
	M.update_preview()
end

-- Whether the player is mpv, whose options the view knows.
local function player_is_mpv()
	return vim.fs.basename(config.options.commands.player):match("^mpv") ~= nil
end

-- Starts the player on a source, with the options before it.
local function start_player(target, options, source)
	local player = config.options.commands.player
	local command = vim.list_extend({ player }, options)
	command[#command + 1] = source
	local ok, err = pcall(vim.system, command, { detach = true, stdout = false, stderr = false })
	if not ok then
		vim.notify("Could not start " .. player .. ": " .. tostring(err), vim.log.levels.ERROR, { title = "yt" })
		return
	end
	vim.notify("Playing " .. (target.title or target.id), vim.log.levels.INFO, { title = "yt" })
	if config.options.close_on_play then
		M.close()
	end
end

-- Plays a result, or a file of the library. A result whose video is on disk plays from there.
-- mpv opens no window for audio of its own accord, which leaves nothing to stop it with, so for
-- audio it is told to open one, with the thumbnail in it. The thumbnail is fetched first when it
-- is not on disk yet, and the audio plays without it when there is none.
function M.actions.play(target)
	target = target or current()
	if not target or not target.id then
		return
	end
	local source = target.path
	if not source then
		local video = library.by_id("video")[target.id]
		source = video and video.path or target.url or ("https://www.youtube.com/watch?v=" .. target.id)
	end
	if target.kind ~= "audio" or not player_is_mpv() then
		start_player(target, {}, source)
		return
	end
	thumbnail.get(target.id, function(picture)
		local options = { "--force-window=immediate" }
		if picture then
			options[#options + 1] = "--cover-art-file=" .. picture
		end
		start_player(target, options, source)
	end)
end

-- Adds a result to the downloads: its video, or with the kind "audio", its audio alone.
function M.actions.download(target, kind)
	target = target or M.state.results[M.state.selected]
	if not target then
		return
	end
	local added, reason = queue.add(target, kind)
	if not added then
		local what = kind == "audio" and "the audio of " or ""
		vim.notify(what .. (target.title or target.id) .. ": " .. reason, vim.log.levels.INFO, { title = "yt" })
	end
	M.render()
end

function M.actions.download_audio(target)
	M.actions.download(target, "audio")
end

local function queue_item_under_cursor()
	if not view then
		return nil
	end
	return queue_item(vim.api.nvim_win_get_cursor(view.panes.queue.win)[1])
end

function M.actions.cancel()
	local item = queue_item_under_cursor()
	if item then
		queue.remove(item.id, item.kind)
		M.render()
	end
end

function M.actions.retry()
	local item = queue_item_under_cursor()
	if item then
		queue.retry(item.id, item.kind)
		M.render()
	end
end

-- Deletes the file under the cursor in a half of the library, once it is confirmed. The half is
-- the one the cursor is in when none is given.
function M.actions.delete(name)
	if not view then
		return
	end
	name = name or pane_of(vim.api.nvim_get_current_win())
	if not shelf_kinds[name] then
		return
	end
	local video = view.shelves[name].lines[vim.api.nvim_win_get_cursor(view.panes[name].win)[1]]
	if not video then
		return
	end
	if vim.fn.confirm("Delete " .. video.path .. "?", "&Yes\n&No", 2) ~= 1 then
		return
	end
	local ok, err = library.delete(video.path)
	if not ok then
		vim.notify("Could not delete: " .. tostring(err), vim.log.levels.ERROR, { title = "yt" })
	end
	M.render()
end

function M.actions.focus(name)
	if view and view.panes[name] and valid_win(view.panes[name].win) then
		vim.api.nvim_set_current_win(view.panes[name].win)
	end
end

function M.actions.cycle(step)
	if not view then
		return
	end
	-- From the thumbnail, which Tab does not stop at, Tab moves on as from the results.
	local name = pane_of(vim.api.nvim_get_current_win())
	local index = 1
	for position, other in ipairs(M.focus_order) do
		if other == name or (name == "preview" and other == "results") then
			index = position
		end
	end
	local count = #M.focus_order
	M.actions.focus(M.focus_order[(index - 1 + step) % count + 1])
end

-- Maps every key of an action. An action without keys gets none.
local function map(buf, modes, keys, action)
	for _, lhs in ipairs(config.key_list(keys)) do
		vim.keymap.set(modes, lhs, function()
			action()
		end, { buffer = buf, nowait = true, silent = true })
	end
end

-- The keys every list has, and the thumbnail too.
local function map_list_keys(buf)
	local keys = config.options.keys
	map(buf, "n", keys.lists.close, M.close)
	map(buf, "n", keys.lists.search, function()
		M.actions.focus("prompt")
	end)
	map(buf, "n", keys.lists.next_pane, function()
		M.actions.cycle(1)
	end)
	map(buf, "n", keys.lists.previous_pane, function()
		M.actions.cycle(-1)
	end)
	map(buf, "n", keys.lists.toggle_preview, M.actions.toggle_preview)
end

local function set_keymaps()
	local actions = M.actions
	local keys = config.options.keys
	local function next_pane()
		actions.cycle(1)
	end
	local function previous_pane()
		actions.cycle(-1)
	end
	for _, name in ipairs({ "results", "queue", "feeds", "videos", "audio" }) do
		map_list_keys(view.panes[name].buf)
	end

	local prompt = view.panes.prompt.buf
	map(prompt, { "n", "i" }, keys.prompt.submit, actions.submit)
	map(prompt, "i", keys.prompt.cancel, actions.cancel_search)
	map(prompt, { "n", "i" }, keys.prompt.next, function()
		actions.move(1)
	end)
	map(prompt, { "n", "i" }, keys.prompt.previous, function()
		actions.move(-1)
	end)
	map(prompt, { "n", "i" }, keys.prompt.next_pane, next_pane)
	map(prompt, { "n", "i" }, keys.prompt.previous_pane, previous_pane)
	map(prompt, "n", keys.prompt.close, M.close)

	local results = view.panes.results.buf
	map(results, "n", keys.results.play, function()
		actions.play(M.state.results[M.state.selected])
	end)
	map(results, "n", keys.results.download, actions.download)
	map(results, "n", keys.results.download_audio, actions.download_audio)
	map(results, "n", keys.results.more, actions.more)
	map(results, "n", keys.results.add_channel, function()
		actions.add_channel()
	end)

	local queue_buf = view.panes.queue.buf
	map(queue_buf, "n", keys.downloads.remove, actions.cancel)
	map(queue_buf, "n", keys.downloads.retry, actions.retry)

	local feeds_buf = view.panes.feeds.buf
	local function feed_item()
		return view.feed_lines[vim.api.nvim_win_get_cursor(view.panes.feeds.win)[1]]
	end
	map(feeds_buf, "n", keys.feeds.play, function()
		actions.play(feed_item())
	end)
	map(feeds_buf, "n", keys.feeds.download, function()
		if feed_item() then
			actions.download(feed_item())
		end
	end)
	map(feeds_buf, "n", keys.feeds.download_audio, function()
		if feed_item() then
			actions.download_audio(feed_item())
		end
	end)
	map(feeds_buf, "n", keys.feeds.reload, actions.reload_feeds)
	map(feeds_buf, "n", keys.feeds.remove_channel, function()
		actions.remove_channel()
	end)

	for _, name in ipairs(shelf_names) do
		local buf = view.panes[name].buf
		map(buf, "n", keys.library.play, actions.play)
		map(buf, "n", keys.library.delete, function()
			actions.delete(name)
		end)
		map(buf, "n", keys.library.reload, M.render)
	end
end

local function scratch_buffer(name)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].swapfile = false
	vim.bo[buf].filetype = "yt_" .. name
	-- The name labels the tab. A buffer of an earlier view may still hold it while it is wiped.
	pcall(vim.api.nvim_buf_set_name, buf, name == "prompt" and "yt" or ("yt-" .. name))
	return buf
end

-- Makes the window show a new pane, with the options of a list rather than of a file.
local function make_pane(name, win)
	local buf = scratch_buffer(name)
	-- A split copies the options of the window it came from, and winfixbuf would refuse the buffer.
	pcall(function()
		vim.wo[win].winfixbuf = false
	end)
	vim.api.nvim_win_set_buf(win, buf)
	local options = {
		number = false,
		relativenumber = false,
		signcolumn = "no",
		foldcolumn = "0",
		statuscolumn = "",
		colorcolumn = "",
		spell = false,
		list = false,
		wrap = name == "preview",
		cursorline = name ~= "preview" and name ~= "prompt",
		-- The window bar carries the title, so the status line under a pane is only a separator,
		-- and the lines past the end of a list stay empty.
		statusline = " ",
		fillchars = "eob: ",
	}
	for option, value in pairs(options) do
		vim.wo[win][option] = value
	end
	pcall(function()
		vim.wo[win].winfixbuf = true
	end)
	if name ~= "prompt" then
		vim.bo[buf].modifiable = false
	end
	view.panes[name] = { win = win, buf = buf }
	return win
end

-- The share of the rows that the downloads and the library take, and the rows the downloads take
-- from the results on top of their share. The results take the rest, and the prompt one line.
local downloads_share, library_share, downloads_extra = 0.2, 0.3, 5

-- Splits the library, and the results when the thumbnail shows, into two halves, and shares the
-- rows between the lists, with the prompt kept at one line.
local function align()
	local panes = view.panes
	local width = vim.o.columns
	local right_half = width - math.floor(width / 2) - 1
	vim.api.nvim_win_set_width(panes.audio.win, right_half)
	vim.api.nvim_win_set_width(panes.feeds.win, right_half)
	if panes.preview and valid_win(panes.preview.win) then
		vim.api.nvim_win_set_width(panes.preview.win, right_half)
	end
	-- The rows of the column, from the top of the downloads to the top of the prompt, less the
	-- separators between the panes. A list made smaller by hand gives its rows to the prompt, so
	-- the prompt is put back to one line before they are counted.
	local function top(name)
		return vim.api.nvim_win_get_position(panes[name].win)[1]
	end
	local function height(name)
		return vim.api.nvim_win_get_height(panes[name].win)
	end
	local separators = top("prompt") - top("queue") - height("queue") - height("videos") - height("results")
	vim.api.nvim_win_set_height(panes.prompt.win, 1)
	local rows = top("prompt") - top("queue") - separators
	-- A pane needs a row for its window bar and one for a line of text.
	local library_rows = math.max(2, math.floor(rows * library_share))
	-- The results keep at least two rows of their own when the screen is low.
	local downloads = math.max(2, math.min(math.floor(rows * downloads_share) + downloads_extra, rows - library_rows - 2))
	vim.api.nvim_win_set_height(panes.queue.win, downloads)
	vim.api.nvim_win_set_height(panes.videos.win, library_rows)
	vim.api.nvim_win_set_height(panes.results.win, math.max(2, rows - downloads - library_rows))
end

function M.equalize()
	if not view then
		return
	end
	-- A pane that was closed takes the view with it, a moment later.
	for _, pane in pairs(view.panes) do
		if not valid_win(pane.win) then
			return
		end
	end
	align()
	view.preview_id = nil
	M.update_preview()
end

-- Whether the thumbnail is shown is kept between sessions, in a file beside the queue.
local function preview_choice_file()
	return vim.fs.joinpath(config.options.state_dir, "view.json")
end

local function set_show_preview(shown)
	M.state.show_preview = shown
	require("yt.files").write(preview_choice_file(), vim.json.encode({ show_preview = shown }))
end

-- Returns the choice saved last, or the preview option when there is none.
local function saved_show_preview()
	local file = io.open(preview_choice_file(), "r")
	if file then
		local ok, payload = pcall(vim.json.decode, file:read("*a"))
		file:close()
		if ok and type(payload) == "table" and type(payload.show_preview) == "boolean" then
			return payload.show_preview
		end
	end
	return config.options.preview
end

local function set_autocmds()
	view.augroup = vim.api.nvim_create_augroup("yt.view", { clear = true })
	local group = view.augroup

	vim.api.nvim_create_autocmd("VimResized", { group = group, callback = M.equalize })
	-- A colour scheme clears the highlight groups, so the links are set again.
	vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_highlights })
	vim.api.nvim_create_autocmd("WinResized", {
		group = group,
		callback = function()
			if not view then
				return
			end
			local resized = vim.v.event.windows or {}
			if view.panes.preview and vim.tbl_contains(resized, view.panes.preview.win) then
				view.preview_id = nil
				M.update_preview()
			end
			-- The titles in the lists are cut to the width of their pane.
			if vim.tbl_contains(resized, view.panes.queue.win) then
				render_queue()
			end
			if vim.tbl_contains(resized, view.panes.feeds.win) then
				render_feeds()
			end
			if vim.tbl_contains(resized, view.panes.results.win) then
				render_results()
			end
			if vim.tbl_contains(resized, view.panes.videos.win) or vim.tbl_contains(resized, view.panes.audio.win) then
				render_library()
			end
		end,
	})
	-- Closing the thumbnail hides it. Closing any other pane takes the whole view with it, and so
	-- does closing the tab.
	vim.api.nvim_create_autocmd("WinClosed", {
		group = group,
		callback = function(event)
			local name = pane_of(tonumber(event.match))
			if name == "preview" then
				image.clear(view.panes.preview.buf)
				view.panes.preview = nil
				set_show_preview(false)
				vim.schedule(M.equalize)
			elseif name then
				vim.schedule(M.close)
			end
		end,
	})
	vim.api.nvim_create_autocmd("TabClosed", {
		group = group,
		callback = function()
			if view and not vim.api.nvim_tabpage_is_valid(view.tab) then
				M.close()
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinEnter", {
		group = group,
		callback = function()
			local name = pane_of(vim.api.nvim_get_current_win())
			if name == "prompt" then
				vim.cmd("startinsert!")
			end
			if name then
				view.preview_id = nil
				M.update_preview()
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinLeave", {
		group = group,
		callback = function()
			if pane_of(vim.api.nvim_get_current_win()) == "prompt" then
				vim.cmd("stopinsert")
			end
		end,
	})
	vim.api.nvim_create_autocmd("CursorMoved", {
		group = group,
		buffer = view.panes.results.buf,
		callback = function()
			if #M.state.results > 0 and not M.state.searching then
				M.state.selected = vim.api.nvim_win_get_cursor(view.panes.results.win)[1]
				render_prompt_info()
				M.update_preview()
			end
		end,
	})
	for _, name in ipairs({ "queue", "feeds", "videos", "audio" }) do
		vim.api.nvim_create_autocmd("CursorMoved", { group = group, buffer = view.panes[name].buf, callback = M.update_preview })
	end
	-- The prompt holds one line.
	vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
		group = group,
		buffer = view.panes.prompt.buf,
		callback = function()
			local buf = view.panes.prompt.buf
			if vim.api.nvim_buf_line_count(buf) > 1 then
				local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), " ")
				vim.api.nvim_buf_set_lines(buf, 0, -1, false, { text })
			end
		end,
	})
end

function M.is_open()
	return view ~= nil
end

-- The panes of the open view and its tab, for the tests.
function M._view()
	return view
end

-- Opens the thumbnail in the right half of the results.
local function open_preview()
	local win
	vim.api.nvim_win_call(view.panes.results.win, function()
		vim.cmd("rightbelow vsplit")
		win = vim.api.nvim_get_current_win()
	end)
	make_pane("preview", win)
	set_title("preview")
	map_list_keys(view.panes.preview.buf)
end

-- Shows the thumbnail when it is hidden, and hides it when it is shown. The results take the whole
-- width while it is hidden.
function M.actions.toggle_preview()
	if not view then
		return
	end
	local pane = view.panes.preview
	if pane and valid_win(pane.win) then
		image.clear(pane.buf)
		view.panes.preview = nil
		set_show_preview(false)
		vim.api.nvim_win_close(pane.win, true)
	else
		set_show_preview(true)
		open_preview()
	end
	align()
	view.preview_id = nil
	M.update_preview()
end

local function build()
	vim.cmd("tabnew")
	local first_buf = vim.api.nvim_get_current_buf()
	view = { tab = vim.api.nvim_get_current_tabpage(), panes = {}, queue_lines = {}, feed_lines = {}, shelves = {} }
	for _, name in ipairs(shelf_names) do
		view.shelves[name] = { items = {}, lines = {}, by_id = {} }
	end

	make_pane("queue", vim.api.nvim_get_current_win())
	if vim.api.nvim_buf_is_valid(first_buf) then
		pcall(vim.api.nvim_buf_delete, first_buf, { force = true })
	end
	vim.cmd("rightbelow split")
	local videos = make_pane("videos", vim.api.nvim_get_current_win())
	vim.cmd("rightbelow split")
	make_pane("results", vim.api.nvim_get_current_win())
	vim.cmd("rightbelow split")
	local prompt = make_pane("prompt", vim.api.nvim_get_current_win())
	-- The audio is split off the videos and the RSS feeds off the downloads last, so the results and
	-- the prompt span the whole width.
	vim.api.nvim_win_call(videos, function()
		vim.cmd("rightbelow vsplit")
		make_pane("audio", vim.api.nvim_get_current_win())
	end)
	vim.api.nvim_win_call(view.panes.queue.win, function()
		vim.cmd("rightbelow vsplit")
		make_pane("feeds", vim.api.nvim_get_current_win())
	end)
	set_title("prompt")
	-- The prompt shows one line of text, under the row of its window bar.
	vim.api.nvim_win_set_height(prompt, 1)
	vim.wo[prompt].winfixheight = true
	if M.state.show_preview == nil then
		M.state.show_preview = saved_show_preview()
	end
	if M.state.show_preview then
		open_preview()
	end
	align()
end

-- Opens the view, or goes to its tab when it is open.
function M.open()
	if view and vim.api.nvim_tabpage_is_valid(view.tab) then
		vim.api.nvim_set_current_tabpage(view.tab)
		return
	end
	set_highlights()
	queue.ensure_loaded()
	feeds.load()
	load_last_search()
	build()
	if M.state.query then
		vim.api.nvim_buf_set_lines(view.panes.prompt.buf, 0, -1, false, { M.state.query })
	end

	set_keymaps()
	set_autocmds()
	view.unsubscribe = queue.on_change(function()
		if not view then
			return
		end
		-- A download that finished leaves the queue and joins the library, so the download folder is
		-- read again only when the queue has fewer or more downloads than before.
		local count = #queue.items
		if count ~= view.queue_count then
			view.queue_count = count
			render_library()
		end
		render_queue()
		render_results()
		render_feeds()
	end)
	view.queue_count = #queue.items
	M.render()
	-- The thumbnails of the library are fetched now, all together, so moving through it finds each
	-- one on disk. Those already there cost one look at the disk each.
	for _, name in ipairs(shelf_names) do
		for _, video in ipairs(view.shelves[name].items) do
			thumbnail.get(video.id, function() end)
		end
	end
	for _, item in ipairs(feeds.state.items) do
		thumbnail.get(item.id, function() end)
	end
	if feeds.stale() then
		fetch_feeds()
	end
	-- While the view is open, the feeds are fetched again every feeds_refresh minutes.
	local period = feeds.refresh_seconds() * 1000
	view.feeds_timer = vim.uv.new_timer()
	view.feeds_timer:start(
		period,
		period,
		vim.schedule_wrap(function()
			if view then
				fetch_feeds()
			end
		end)
	)
	-- The cursor starts in the results, and / takes it to the prompt.
	M.actions.focus("results")
	vim.cmd("stopinsert")
end

-- Closes the view and its tab. The search, the queue and the downloads stay.
function M.close()
	if not view then
		return
	end
	local closing = view
	view = nil
	vim.cmd("stopinsert")
	closing.unsubscribe()
	closing.feeds_timer:stop()
	closing.feeds_timer:close()
	pcall(vim.api.nvim_del_augroup_by_id, closing.augroup)
	if closing.panes.preview then
		image.clear(closing.panes.preview.buf)
	end
	if not vim.api.nvim_tabpage_is_valid(closing.tab) then
		return
	end
	if #vim.api.nvim_list_tabpages() > 1 then
		vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(closing.tab))
	else
		-- The only tab cannot be closed, so it is left with one empty window. The window of the pane
		-- that was closed is gone, so any window still in the tab will do.
		local win = vim.api.nvim_tabpage_list_wins(closing.tab)[1]
		vim.api.nvim_set_current_win(win)
		vim.wo[win].winfixbuf = false
		vim.cmd("enew")
		vim.cmd("only")
	end
end

-- Opens the view, goes back to the tab before it when the view is the current tab.
function M.toggle()
	if view and vim.api.nvim_get_current_tabpage() == view.tab then
		if not pcall(vim.cmd, "tabnext #") then
			vim.cmd("tabprevious")
		end
	else
		M.open()
	end
end

return M
