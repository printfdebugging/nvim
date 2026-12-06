-- Shared by the specs: a fresh setup in a temporary folder with the stand-in programs from
-- tests/bin, and a few checks.

local M = {}

M.root = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(debug.getinfo(1, "S").source:sub(2))))
M.bin = vim.fs.joinpath(M.root, "tests", "bin")
M.fixtures = vim.fs.joinpath(M.root, "tests", "fixtures")

local stub_variables = {
	"YT_STUB_FAIL",
	"YT_STUB_REJECT_COOKIES",
	"YT_STUB_DELAY",
	"YT_STUB_MISSING",
	"YT_STUB_NO_MORE",
	"YT_STUB_EXIT",
}

-- Points yt.nvim at a new temporary folder and the stand-in programs, and forgets the state of the
-- test before. Returns the folder.
function M.setup(options)
	local dir = vim.fn.tempname()
	vim.fn.mkdir(dir, "p")
	for _, name in ipairs(stub_variables) do
		vim.env[name] = nil
	end
	vim.env.YT_STUB_CALLS = vim.fs.joinpath(dir, "yt-dlp-calls")
	vim.env.YT_STUB_PLAYED = vim.fs.joinpath(dir, "played")
	vim.env.YT_STUB_CURL_LOG = vim.fs.joinpath(dir, "curl-calls")
	vim.env.YT_STUB_CURL_RUNS = vim.fs.joinpath(dir, "curl-runs")
	vim.env.YT_STUB_SEARCH = vim.fs.joinpath(M.fixtures, "search.json")
	vim.env.YT_STUB_FEED = vim.fs.joinpath(M.fixtures, "feed.xml")

	M.notes = {}
	vim.notify = function(message)
		table.insert(M.notes, message)
	end

	require("yt.config").setup(vim.tbl_deep_extend("force", {
		results = 5,
		download_dir = vim.fs.joinpath(dir, "videos"),
		audio_dir = vim.fs.joinpath(dir, "audio"),
		thumbnail_dir = vim.fs.joinpath(dir, "thumbnails"),
		state_dir = vim.fs.joinpath(dir, "state"),
		commands = {
			yt_dlp = vim.fs.joinpath(M.bin, "yt-dlp"),
			player = vim.fs.joinpath(M.bin, "mpv"),
			curl = vim.fs.joinpath(M.bin, "curl"),
		},
	}, options or {}))
	require("yt.queue")._reset()
	require("yt.feeds")._reset()
	return dir
end

function M.read_lines(path)
	local file = io.open(path, "r")
	if not file then
		return {}
	end
	local lines = {}
	for line in file:lines() do
		lines[#lines + 1] = line
	end
	file:close()
	return lines
end

-- Makes an empty file, and the folders it is in.
function M.touch(path, time)
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	local file = assert(io.open(path, "w"))
	file:close()
	if time then
		vim.uv.fs_utime(path, time, time)
	end
	return path
end

function M.exists(path)
	return vim.uv.fs_stat(path) ~= nil
end

function M.eq(expected, actual, message)
	if not vim.deep_equal(expected, actual) then
		error(("%sexpected %s, got %s"):format(message and (message .. ": ") or "", vim.inspect(expected), vim.inspect(actual)), 2)
	end
end

function M.ok(value, message)
	if not value then
		error(message or "expected a true value", 2)
	end
	return value
end

-- Runs the event loop until the condition holds, and fails when it does not within the time.
function M.wait(condition, message, milliseconds)
	if not vim.wait(milliseconds or 5000, condition, 20) then
		error("timed out: " .. (message or "condition"), 2)
	end
end

-- Calls a function that calls back, and returns what it called back with.
function M.await(start, milliseconds)
	local done, values = false, nil
	start(function(...)
		done, values = true, { ... }
	end)
	M.wait(function()
		return done
	end, "callback", milliseconds)
	return unpack(values)
end

return M
