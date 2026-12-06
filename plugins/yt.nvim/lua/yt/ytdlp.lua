-- Running yt-dlp: the command lines, and searching.

local config = require("yt.config")

local M = {}

local function readable(path)
	return path ~= nil and vim.uv.fs_access(path, "R") == true
end

-- Returns the command lines to try in turn: with the cookies first when there are any, and then
-- without them, because cookies that YouTube refuses make yt-dlp stop before it does any work.
-- yt-dlp reads no configuration file of its own, so it does only what these arguments say. A
-- configuration file could, for one, make it read the cookies of a web browser.
function M.attempts(arguments)
	local options = config.options
	local base = { options.commands.yt_dlp, "--ignore-config" }
	local plain = vim.list_extend(vim.deepcopy(base), arguments)
	if not readable(options.cookies) then
		return { plain }
	end
	local with_cookies = vim.list_extend(vim.list_extend(vim.deepcopy(base), { "--cookies", options.cookies }), arguments)
	return { with_cookies, plain }
end

-- Returns the last line of yt-dlp's error output that says what went wrong.
function M.error_line(text, code)
	local last
	for line in (text or ""):gmatch("[^\r\n]+") do
		if line:match("ERROR") then
			last = line
		end
	end
	if last then
		return last
	elseif code == nil then
		return "the download stopped while Neovim was closed, and left no video"
	end
	return ("yt-dlp stopped with code %d"):format(code)
end

-- Runs the command lines one after the other until one works, and calls back with the result of
-- the one that worked, or of the first one when none did. The first is the one that says what the
-- cookies did.
function M.run(arguments, callback)
	local attempts = M.attempts(arguments)
	local first

	local function try(index)
		local ok, err = pcall(vim.system, attempts[index], { text = true }, function(result)
			first = first or result
			if result.code ~= 0 and index < #attempts then
				try(index + 1)
				return
			end
			vim.schedule(function()
				callback(result.code == 0 and result or first)
			end)
		end)
		if not ok then
			vim.schedule(function()
				callback({ code = -1, stdout = "", stderr = "ERROR: could not run " .. attempts[index][1] .. ": " .. tostring(err) })
			end)
		end
	end
	try(1)
end

local function text_or_nil(value)
	if type(value) == "string" and value ~= "" then
		return value
	end
	return nil
end

-- Whether a text is a video id: letters, digits, "-" and "_". An id names files, such as its
-- thumbnail and its download log, so nothing else is taken for one.
function M.valid_id(id)
	return type(id) == "string" and id:match("^[%w_-]+$") ~= nil
end

-- Turns one entry of yt-dlp's search output into a result, or nothing for an entry that is not a
-- video.
function M.result(entry)
	local id = entry.id
	if not M.valid_id(id) then
		return nil
	end
	return {
		id = id,
		title = text_or_nil(entry.title) or id,
		channel = text_or_nil(entry.channel) or text_or_nil(entry.uploader) or "",
		channel_id = type(entry.channel_id) == "string" and entry.channel_id:match("^UC[%w_-]+$") or nil,
		duration = type(entry.duration) == "number" and entry.duration or nil,
		live = entry.live_status == "is_live" or nil,
		url = "https://www.youtube.com/watch?v=" .. id,
	}
end

-- Searches and calls back with the list of results, or with nothing and the reason. Without first,
-- the search returns the first results. With it, the search returns the results from that one on,
-- such as 26 to 50, so a list can grow by one page at a time.
function M.search(query, callback, first)
	first = first or 1
	local last = first + config.options.results - 1
	local arguments = { "--flat-playlist", "--dump-single-json", "--no-warnings" }
	if first > 1 then
		vim.list_extend(arguments, { "--playlist-items", ("%d-%d"):format(first, last) })
	end
	arguments[#arguments + 1] = ("ytsearch%d:%s"):format(last, query)
	M.run(arguments, function(result)
		if result.code ~= 0 then
			callback(nil, M.error_line(result.stderr, result.code))
			return
		end
		local ok, payload = pcall(vim.json.decode, result.stdout, { luanil = { object = true, array = true } })
		if not ok or type(payload) ~= "table" then
			callback(nil, "yt-dlp printed something that is not JSON")
			return
		end
		local results = {}
		for _, entry in ipairs(payload.entries or {}) do
			results[#results + 1] = M.result(entry)
		end
		callback(results)
	end)
end

return M
