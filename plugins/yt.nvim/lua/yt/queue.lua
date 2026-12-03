-- The download queue. It is saved in the state folder, so it outlives Neovim. Each download runs
-- in a process of its own that writes its output to a log, so a download keeps going when Neovim
-- closes, and the queue picks it up again on the next start.

local config = require("yt.config")
local library = require("yt.library")
local ytdlp = require("yt.ytdlp")

local M = {}

-- The queue, in order. Each item has id, kind, title, channel, duration, added, and state, which
-- is "waiting", "downloading" or "failed". kind is "video" or "audio", and one id can be in the
-- queue once of each kind. A download also has pid, dir, percent and detail, and a
-- failed one has error. A finished download leaves the queue.
M.items = {}

local loaded = false
local handles = {} -- key -> the process started in this session
local listeners = {}
local timer

local function state_path(...)
	return vim.fs.joinpath(config.options.state_dir, ...)
end

function M.file()
	return state_path("queue.json")
end

-- Returns the text that names a download in the queue: its id, and for audio a suffix too.
local function key(id, kind)
	if kind == "audio" then
		return id .. ".audio"
	end
	return id
end

function M.log_path(id, kind)
	return state_path("logs", key(id, kind) .. ".log")
end

local function changed()
	for _, listener in ipairs(listeners) do
		listener()
	end
end

-- Calls the function after every change to the queue, and to the progress of its downloads.
-- Returns a function that stops the calls.
function M.on_change(listener)
	table.insert(listeners, listener)
	return function()
		for index, other in ipairs(listeners) do
			if other == listener then
				table.remove(listeners, index)
				return
			end
		end
	end
end

local warned_about_saving = false

local saved_fields = { "id", "kind", "title", "channel", "duration", "added", "state", "pid", "dir", "error" }

function M.save()
	vim.fn.mkdir(config.options.state_dir, "p")
	local items = {}
	for _, item in ipairs(M.items) do
		local copy = {}
		for _, field in ipairs(saved_fields) do
			copy[field] = item[field]
		end
		items[#items + 1] = copy
	end
	local ok, err = require("yt.files").write(M.file(), vim.json.encode({ items = items }))
	if not ok and not warned_about_saving then
		warned_about_saving = true
		vim.notify("yt.nvim cannot save the download queue: " .. tostring(err), vim.log.levels.ERROR, { title = "yt" })
	end
end

-- Returns the download of the id and the kind, which is "video" when it is left out, and its place.
function M.find(id, kind)
	kind = kind or "video"
	for index, item in ipairs(M.items) do
		if item.id == id and item.kind == kind then
			return item, index
		end
	end
end

local function read(path, last_bytes)
	local file = io.open(path, "rb")
	if not file then
		return nil
	end
	if last_bytes then
		local size = file:seek("end")
		file:seek("set", math.max(0, size - last_bytes))
	end
	local text = file:read("*a")
	file:close()
	return text
end

-- Reads how far a download has got from the end of its log.
local function read_progress(item)
	local text = read(M.log_path(item.id, item.kind), 2048)
	if not text then
		return
	end
	local lines = vim.split(text, "[\r\n]+", { trimempty = true })
	for index = #lines, 1, -1 do
		local percent, detail = library.parse_progress(lines[index])
		if percent then
			item.percent, item.detail = percent, detail
			return
		end
	end
end

-- Whether the process of a download still runs. After a restart the same number can belong to
-- another program, so on Linux the command line of the process has to name the video.
local function alive(item)
	if handles[key(item.id, item.kind)] then
		return true
	end
	if not item.pid or vim.uv.kill(item.pid, 0) ~= 0 then
		return false
	end
	local command_line = read("/proc/" .. item.pid .. "/cmdline")
	if command_line == nil then
		-- Without /proc, as on macOS, ps tells the command line.
		local result = vim.system({ "ps", "-p", tostring(item.pid), "-o", "command=" }, { text = true }):wait()
		command_line = result.code == 0 and result.stdout or ""
	end
	return command_line:find(item.id, 1, true) ~= nil
end

-- A download that stopped part of the way leaves files that are not a video yet.
local function remove_partial_files(item)
	if not item.dir then
		return
	end
	local marker = "[" .. item.id .. "]"
	if not vim.uv.fs_stat(item.dir) then
		return
	end
	for name in vim.fs.dir(item.dir) do
		if name:find(marker, 1, true) and not library.parse_name(name) then
			vim.uv.fs_unlink(vim.fs.joinpath(item.dir, name))
		end
	end
end

local stop_timer, start_timer

-- Settles a download whose process has ended: a file on disk leaves the queue, and anything else
-- is a failure, with the reason yt-dlp gave. A process that ended with an error failed even when
-- it left a file, such as the audio it could not move into a file of its own. The code is nil
-- for a process that ended while Neovim was closed, and then the file on disk decides. A process that was stopped can report its end after
-- the same video was added again, so the report counts only for the process it names.
local function finish(id, kind, code, pid)
	local item, index = M.find(id, kind)
	if not item or item.state ~= "downloading" or (pid and item.pid ~= pid) then
		return
	end
	handles[key(id, kind)] = nil
	if (code == nil or code == 0) and library.by_id(kind)[id] then
		table.remove(M.items, index)
		vim.uv.fs_unlink(M.log_path(id, kind))
		vim.notify((kind == "audio" and "Saved the audio of " or "Saved ") .. item.title, vim.log.levels.INFO, { title = "yt" })
	else
		item.state = "failed"
		item.pid, item.percent, item.detail = nil, nil, nil
		item.error = ytdlp.error_line(read(M.log_path(id, kind), 8192), code)
	end
	M.save()
	M.pump()
	changed()
end

-- Quotes a text for sh. vim.fn.shellescape quotes for the shell in 'shell', which may be another
-- shell, such as fish, that reads quotes differently.
local function quote(text)
	return "'" .. text:gsub("'", "'\\''") .. "'"
end

M._quote = quote

-- Returns the command that downloads a video, or its audio. The shell writes the output of every
-- attempt to the log and stops at the first one that works.
local function command(item, dir)
	local options = config.options
	local arguments = { "--newline", "--no-warnings", "--output", vim.fs.joinpath(dir, "%(title)s [%(id)s].%(ext)s") }
	vim.list_extend(arguments, item.kind == "audio" and options.audio_args or options.download_args)
	arguments[#arguments + 1] = "https://www.youtube.com/watch?v=" .. item.id
	local attempts = {}
	for _, attempt in ipairs(ytdlp.attempts(arguments)) do
		attempts[#attempts + 1] = table.concat(vim.tbl_map(quote, attempt), " ")
	end
	local script = 'exec >"$1" 2>&1; ' .. table.concat(attempts, " || ")
	return { "sh", "-c", script, "sh", M.log_path(item.id, item.kind) }
end

local function start(item)
	vim.fn.mkdir(state_path("logs"), "p")
	local dir = library.target_dir(os.time(), item.kind)
	item.state, item.dir, item.error, item.percent, item.detail = "downloading", dir, nil, nil, nil
	local id, kind = item.id, item.kind
	local pid
	local ok, process = pcall(vim.system, command(item, dir), { detach = true, stdout = false, stderr = false }, function(result)
		vim.schedule(function()
			finish(id, kind, result.code, pid)
		end)
	end)
	if not ok then
		item.state, item.error = "failed", "could not run sh: " .. tostring(process)
		return
	end
	handles[key(id, kind)] = process
	pid = process.pid
	item.pid = pid
end

-- Starts waiting downloads while fewer than parallel_downloads run.
function M.pump()
	local running = 0
	for _, item in ipairs(M.items) do
		if item.state == "downloading" then
			running = running + 1
		end
	end
	for _, item in ipairs(M.items) do
		if running >= config.options.parallel_downloads then
			break
		end
		if item.state == "waiting" then
			start(item)
			if item.state == "downloading" then
				running = running + 1
			end
		end
	end
	M.save()
	start_timer()
end

-- Reads the progress of every download, and settles the ones whose process ended while Neovim
-- was closed, which no exit callback reports.
function M.tick()
	for _, item in ipairs(vim.deepcopy(M.items)) do
		if item.state == "downloading" then
			if alive(item) then
				read_progress(M.find(item.id, item.kind))
			else
				finish(item.id, item.kind, nil, item.pid)
			end
		end
	end
	-- A download that ended may have started the next one, so the queue is looked at as it is now.
	local busy = false
	for _, item in ipairs(M.items) do
		busy = busy or item.state == "downloading"
	end
	if not busy then
		stop_timer()
	end
	changed()
end

start_timer = function()
	if timer then
		return
	end
	timer = assert(vim.uv.new_timer())
	timer:start(1000, 1000, vim.schedule_wrap(M.tick))
end

stop_timer = function()
	if timer then
		timer:stop()
		timer:close()
		timer = nil
	end
end

function M.load()
	loaded = true
	M.items = {}
	local text = read(M.file())
	local ok, payload = pcall(vim.json.decode, text or "", { luanil = { object = true, array = true } })
	if ok and type(payload) == "table" and type(payload.items) == "table" then
		for _, item in ipairs(payload.items) do
			if type(item) == "table" and type(item.id) == "string" and type(item.state) == "string" then
				-- A queue saved before audio downloads existed holds videos only.
				item.kind = item.kind == "audio" and "audio" or "video"
				M.items[#M.items + 1] = item
			end
		end
	end
	for _, item in ipairs(M.items) do
		if item.state == "downloading" then
			read_progress(item)
		end
	end
	M.tick()
	M.pump()
end

function M.ensure_loaded()
	if not loaded then
		M.load()
	end
end

-- Adds a search result to the end of the queue, as a video or, with the kind "audio", as audio
-- alone. Returns true, or false and the reason it was not added. A failed download that is added
-- again is tried again.
function M.add(result, kind)
	kind = kind or "video"
	M.ensure_loaded()
	local item = M.find(result.id, kind)
	if item and item.state == "failed" then
		M.retry(result.id, kind)
		return true
	elseif item then
		return false, "already in the queue"
	end
	if library.by_id(kind)[result.id] then
		return false, "already downloaded"
	end
	M.items[#M.items + 1] = {
		id = result.id,
		kind = kind,
		title = result.title,
		channel = result.channel,
		duration = result.duration,
		added = os.time(),
		state = "waiting",
	}
	M.pump()
	changed()
	return true
end

-- Takes a download out of the queue, and stops it when it runs. The kind is "video" when it is
-- left out.
function M.remove(id, kind)
	M.ensure_loaded()
	local item, index = M.find(id, kind)
	if not item then
		return
	end
	kind = item.kind
	table.remove(M.items, index)
	if item.state == "downloading" then
		handles[key(id, kind)] = nil
		-- The download runs in a process group of its own, which holds the shell and yt-dlp.
		if item.pid and alive(item) then
			vim.uv.kill(-item.pid, "sigterm")
		end
		-- yt-dlp needs a moment to stop before the files it wrote can go. A video added again in
		-- that moment is downloading into the same files, so they stay.
		vim.defer_fn(function()
			if not M.find(id, kind) then
				remove_partial_files(item)
			end
		end, 500)
	end
	vim.uv.fs_unlink(M.log_path(id, kind))
	M.pump()
	changed()
end

function M.retry(id, kind)
	local item = M.find(id, kind)
	if item and item.state == "failed" then
		item.state, item.error = "waiting", nil
		M.pump()
		changed()
	end
end

-- Forgets the state of this session, for the tests.
function M._reset()
	stop_timer()
	M.items, handles, listeners, loaded = {}, {}, {}, false
end

return M
