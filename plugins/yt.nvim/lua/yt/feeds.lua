-- The RSS feeds of the channels listed in the feeds option. YouTube gives each channel a feed of its
-- newest videos, at an address that takes the id of the channel. A channel given by its handle, such
-- as @name, is looked up once with yt-dlp, and its id is kept in a file for the next time. That file
-- is feed-channels.json beside the feeds file, so it can be kept with it, or in state_dir when there
-- is no feeds file.

local config = require("yt.config")
local files = require("yt.files")
local ytdlp = require("yt.ytdlp")

local M = {}

-- The videos of all the feeds, newest first, and when they were fetched. fetching is true while a
-- fetch runs, and errors holds one line for each feed that could not be read.
M.state = { items = {}, fetched_at = nil, fetching = false, errors = {}, loaded = false }

local function cache_file()
	return vim.fs.joinpath(config.options.state_dir, "feeds.json")
end

-- The ids of the channels looked up so far, by handle, and the file they were read from.
local channel_ids, channel_ids_file = nil, nil

local function channels_file()
	local feeds_file = M.file_path()
	local dir = feeds_file and vim.fs.dirname(feeds_file) or config.options.state_dir
	return vim.fs.joinpath(dir, "feed-channels.json")
end

local function read_json(path)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	local ok, payload = pcall(vim.json.decode, file:read("*a"), { luanil = { object = true, array = true } })
	file:close()
	return ok and type(payload) == "table" and payload or nil
end

local function known_channels()
	local path = channels_file()
	if channel_ids_file ~= path then
		channel_ids, channel_ids_file = read_json(path) or {}, path
	end
	return channel_ids
end

-- Returns the address of the feed of a channel as the option gives it, or nothing when the channel
-- has to be looked up first. A channel gets the feed of its long uploads: YouTube keeps them in a
-- playlist whose id is the channel id with UULF in place of UC, without the Shorts and the past
-- live streams. The address of a feed is taken as it is.
function M.feed_url(channel)
	if channel:match("^https?://[^/]*youtube%.com/feeds/") then
		return channel
	end
	local id = channel:match("^(UC[%w_-]+)$") or channel:match("youtube%.com/channel/(UC[%w_-]+)") or known_channels()[channel]
	if id then
		return "https://www.youtube.com/feeds/videos.xml?playlist_id=UULF" .. id:sub(3)
	end
	return nil
end

-- The address yt-dlp is given to look up a channel: @name becomes the page of that handle.
local function channel_page(channel)
	if channel:match("^@") then
		return "https://www.youtube.com/" .. channel
	end
	return channel
end

-- Looks up the id of a channel with yt-dlp, and calls back with the address of its feed, or with
-- nothing and the reason.
local function look_up(channel, callback)
	local arguments = { "--flat-playlist", "--dump-single-json", "--no-warnings", "--playlist-items", "1", channel_page(channel) }
	ytdlp.run(arguments, function(result)
		local ok, payload = pcall(vim.json.decode, result.stdout or "")
		local id = result.code == 0 and ok and type(payload) == "table" and payload.channel_id
		if type(id) ~= "string" or not id:match("^UC[%w_-]+$") then
			callback(nil, channel .. ": " .. (result.code == 0 and "no channel found" or ytdlp.error_line(result.stderr, result.code)))
			return
		end
		known_channels()[channel] = id
		files.write(channels_file(), vim.json.encode(known_channels()))
		callback(M.feed_url(channel))
	end)
end

local entities = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'" }

local function unescape(text)
	return (text:gsub("&(#?x?)(%w+);", function(kind, name)
		if kind == "" then
			return entities[name]
		end
		local code = tonumber(name, kind == "#x" and 16 or 10)
		return code and vim.fn.nr2char(code) or nil
	end))
end

-- Returns the videos of a feed, each with its id, title, channel and the time it was published as
-- "YYYY-MM-DDTHH:MM:SS+00:00".
function M.parse(xml)
	local items = {}
	for entry in xml:gmatch("<entry>(.-)</entry>") do
		local id = entry:match("<yt:videoId>(.-)</yt:videoId>")
		if ytdlp.valid_id(id) then
			local title = unescape(entry:match("<title>(.-)</title>") or id)
			items[#items + 1] = {
				id = id,
				title = title,
				channel = unescape(entry:match("<author>%s*<name>(.-)</name>") or ""),
				published = entry:match("<published>(.-)</published>") or "",
				url = "https://www.youtube.com/watch?v=" .. id,
			}
		end
	end
	return items
end

-- Seconds since 1970 of a time as the feeds write it. The time is in UTC with an offset after it.
function M.timestamp(published)
	local y, mo, d, h, mi, s, sign, oh, om = published:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)([+-])(%d+):(%d+)")
	if not y then
		return nil
	end
	local local_time = os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = s })
	-- os.time reads the table as local time, so the offset of the local zone from UTC is added back.
	local now = os.time()
	local zone = os.difftime(now, os.time(os.date("!*t", now)))
	local offset = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "+" and 1 or -1)
	return local_time + zone - offset
end

-- Reads the videos fetched in an earlier session, once.
function M.load()
	if M.state.loaded then
		return
	end
	M.state.loaded = true
	local payload = read_json(cache_file())
	if payload and type(payload.items) == "table" then
		M.state.items = payload.items
		M.state.fetched_at = tonumber(payload.fetched_at)
	end
end

-- The seconds between two fetches of the feeds: the feeds_refresh option, which is in minutes.
function M.refresh_seconds()
	return math.max(1, (tonumber(config.options.feeds_refresh) or 60) * 60)
end

-- Whether the videos on hand were fetched longer ago than feeds_refresh, or there are none yet.
function M.stale()
	return not M.state.fetched_at or os.time() - M.state.fetched_at >= M.refresh_seconds()
end

-- The day a video was published, as YYYY-MM-DD in the local time zone.
function M.day(published)
	local time = M.timestamp(published)
	return time and os.date("%Y-%m-%d", time) or published:sub(1, 10)
end

local function fetch_feed(url, callback)
	local command = { config.options.commands.curl, "--silent", "--show-error", "--fail", "--location", "--max-time", "20", url }
	local ok, err = pcall(vim.system, command, { text = true }, function(result)
		vim.schedule(function()
			if result.code ~= 0 then
				callback(nil, vim.trim(result.stderr ~= "" and result.stderr or ("curl stopped with code " .. result.code)))
			else
				callback(M.parse(result.stdout))
			end
		end)
	end)
	if not ok then
		vim.schedule(function()
			callback(nil, "could not run curl: " .. tostring(err))
		end)
	end
end

-- The path of the feeds file, with ~ and the environment variables in it expanded, or nil.
function M.file_path()
	local path = config.options.feeds_file
	if type(path) ~= "string" or path == "" then
		return nil
	end
	return vim.fs.normalize(path, { expand_env = true })
end

-- Reads one entry of the feeds option or of the feeds file: a channel or a feed as text, or a table
-- { url = channel or feed, name = the name its videos show under }. Returns { source, name }.
local function parse_entry(entry)
	if type(entry) == "string" then
		entry = { url = entry }
	end
	if type(entry) ~= "table" or type(entry.url) ~= "string" or vim.trim(entry.url) == "" then
		return nil
	end
	return { source = vim.trim(entry.url), name = type(entry.name) == "string" and entry.name or nil }
end

-- Returns the list the feeds file returns. A file that cannot be run gives nothing, and the reason.
local function file_entries(path)
	local ok, entries = pcall(dofile, path)
	if not ok then
		return nil, tostring(entries)
	elseif type(entries) ~= "table" then
		return nil, "the feeds file " .. path .. " returns no list"
	end
	return entries
end

-- Returns the channels of the feeds option, then those of the feeds file, each once, as
-- { source, name }. A feeds file that cannot be read is reported in the errors.
function M.channels(errors)
	local channels, seen = {}, {}
	local function add(entry)
		local channel = parse_entry(entry)
		if channel and not seen[channel.source] then
			seen[channel.source] = true
			channels[#channels + 1] = channel
		end
	end
	for _, entry in ipairs(config.options.feeds) do
		add(entry)
	end
	local path = M.file_path()
	if path then
		local entries, err = file_entries(path)
		if err then
			errors[#errors + 1] = err
		end
		for _, entry in ipairs(entries or {}) do
			add(entry)
		end
	end
	return channels
end

-- Fetches every feed at once, and calls back when all of them have answered. The videos of the feeds
-- that answered replace the ones on hand, newest first.
-- A fetch asked for while one runs is made once that one has ended, so a channel added meanwhile is
-- fetched too. Each fetch has a number, and a fetch that is no longer the last one leaves the videos
-- on hand as they are.
local generation = 0

function M.fetch(callback)
	if M.state.fetching then
		M.state.fetch_again = true
		return
	end
	generation = generation + 1
	local this_fetch = generation
	local errors = {}
	local channels = M.channels(errors)
	if #channels == 0 then
		M.state.items, M.state.errors = {}, errors
		callback()
		return
	end
	M.state.fetching = true
	local pending, items = #channels, {}
	local function done(found, err)
		vim.list_extend(items, found or {})
		if err then
			errors[#errors + 1] = err
		end
		pending = pending - 1
		if pending > 0 or this_fetch ~= generation then
			return
		end
		table.sort(items, function(a, b)
			return a.published > b.published
		end)
		M.state.fetching, M.state.errors = false, errors
		if #items > 0 or #errors == 0 then
			M.state.items, M.state.fetched_at = items, os.time()
			files.write(cache_file(), vim.json.encode({ items = items, fetched_at = M.state.fetched_at }))
		end
		callback()
		if M.state.fetch_again then
			M.state.fetch_again = false
			M.fetch(callback)
		end
	end
	for _, channel in ipairs(channels) do
		local label = channel.name or channel.source
		local function with_url(url, err)
			if url then
				fetch_feed(url, function(found, fetch_err)
					for _, item in ipairs(found or {}) do
						item.channel = channel.name or item.channel
						item.source = channel.source
					end
					done(found, fetch_err and (label .. ": " .. fetch_err))
				end)
			else
				done(nil, err)
			end
		end
		local url = M.feed_url(channel.source)
		if url then
			with_url(url)
		else
			look_up(channel.source, with_url)
		end
	end
end

-- The address of the feed of the long uploads of a channel, by its id.
function M.channel_feed(channel_id)
	return M.feed_url(channel_id)
end

local function read_text(path)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	local text = file:read("*a")
	file:close()
	return text
end

-- Writes the feeds file, and runs it. A file that no longer runs is put back as it was, and the
-- reason is returned.
local function write_checked(path, text, before)
	local ok, err = files.write(path, text)
	if not ok then
		return nil, tostring(err)
	end
	local _, run_err = file_entries(path)
	if run_err then
		if before then
			files.write(path, before)
		else
			os.remove(path)
		end
		return nil, "the feeds file would not run after the change, so it is left as it was: " .. run_err
	end
	return true
end

-- Adds a channel to the feeds file, as the feed of its long uploads with its name. The entry goes on
-- a line of its own before the last } of the file, so the rest of the file stays as it is. Returns
-- true, or nothing and the reason.
function M.add_channel(channel_id, name)
	local path = M.file_path()
	if not path then
		return nil, "set feeds_file to add channels"
	end
	local url = M.channel_feed(channel_id)
	for _, channel in ipairs(M.channels({})) do
		if channel.source == channel_id or M.feed_url(channel.source) == url then
			return nil, "already in the feeds"
		end
	end
	local entry = ("\t{ url = %q, name = %q },\n"):format(url, name)
	local before = read_text(path)
	local text
	if not before then
		text = "return {\n" .. entry .. "}\n"
	else
		local last = before:match(".*()}")
		if not last then
			return nil, "the feeds file has no } to add the channel before"
		end
		local line_start = last
		while line_start > 1 and before:sub(line_start - 1, line_start - 1) ~= "\n" do
			line_start = line_start - 1
		end
		-- A } with more than spaces before it on its line gets the entry on a line of its own.
		if before:sub(line_start, last - 1):match("%S") then
			text = before:sub(1, last - 1) .. "\n" .. entry .. before:sub(last)
		else
			text = before:sub(1, line_start - 1) .. entry .. before:sub(line_start)
		end
	end
	return write_checked(path, text, before)
end

-- Removes the entry of a channel from the feeds file: the one line that holds it, when that line
-- holds nothing else. Returns true, or nothing and the reason.
function M.remove_channel(source)
	local path = M.file_path()
	local before = path and read_text(path)
	if not before then
		return nil, "it is not in the feeds file"
	end
	local quoted = '"' .. source .. '"'
	local lines, found = vim.split(before, "\n", { plain = true }), {}
	for index, line in ipairs(lines) do
		if line:find(quoted, 1, true) then
			found[#found + 1] = index
		end
	end
	if #found == 0 then
		local in_option = vim.iter(config.options.feeds):any(function(entry)
			return entry == source or (type(entry) == "table" and entry.url == source)
		end)
		return nil, in_option and "it is in the feeds option of setup(), so remove it there" or "it is not in the feeds file"
	end
	local line = lines[found[1]]
	local alone = line:match("^%s*{.*}%s*,?%s*$") or line:match('^%s*"[^"]*"%s*,?%s*$')
	if #found > 1 or not alone or select(2, line:gsub("url%s*=", "")) > 1 then
		return nil, "its entry shares its line with more, so remove it in the feeds file by hand"
	end
	table.remove(lines, found[1])
	return write_checked(path, table.concat(lines, "\n"), before)
end

function M._reset()
	generation = generation + 1
	M.state = { items = {}, fetched_at = nil, fetching = false, errors = {}, loaded = false }
	channel_ids, channel_ids_file = nil, nil
end

return M
