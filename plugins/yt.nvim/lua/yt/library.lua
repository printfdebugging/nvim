-- The downloads on disk, and the small text formats that yt-dlp and the windows use. A download is
-- of one of two kinds: "video" is saved under download_dir, and "audio" under audio_dir.

local config = require("yt.config")

local M = {}

-- A downloaded file is named "title [id].ext" and ends in one of these. A download still running
-- has more after the id, such as ".mp4.part" or ".f137.mp4", so its name does not match.
M.suffixes = { "mp4", "mkv", "webm", "mov", "flv", "avi", "m4v", "3gp", "m4a", "mka", "mp3", "aac", "opus", "ogg", "flac", "wav" }

local suffix_set = {}
for _, suffix in ipairs(M.suffixes) do
	suffix_set[suffix] = true
end

-- Returns the id and the title in a downloaded file name, or nothing for any other file.
function M.parse_name(name)
	local title, id, extension = name:match("^(.-)%s*%[([%w_-]+)%]%.(%w+)$")
	if not id or #id < 6 or not suffix_set[extension:lower()] then
		return nil
	end
	return id, title
end

local function is_directory(path)
	local stat = vim.uv.fs_stat(path)
	return stat ~= nil and stat.type == "directory"
end

local function entries(directory)
	local found = {}
	local handle = vim.uv.fs_scandir(directory)
	while handle do
		local name, kind = vim.uv.fs_scandir_next(handle)
		if not name then
			break
		end
		found[#found + 1] = { name = name, kind = kind }
	end
	return found
end

local function digits(name, count)
	return #name == count and name:match("^%d+$") ~= nil
end

-- Returns the folder the downloads of a kind are saved in. A kind that is not "audio" is "video".
function M.root(kind)
	if kind == "audio" then
		return config.options.audio_dir
	end
	return config.options.download_dir
end

-- Returns every download of a kind, newest first. Each has its id, kind, title, path, size in bytes
-- and the day it belongs to as YYYY-MM-DD: the dated folder it is in, or the day it was last changed
-- for a file directly in the download folder. Without a kind, the videos are read.
function M.scan(kind)
	local root = M.root(kind)
	local directories = { { path = root } }
	for _, year in ipairs(entries(root)) do
		if digits(year.name, 4) and is_directory(vim.fs.joinpath(root, year.name)) then
			for _, month in ipairs(entries(vim.fs.joinpath(root, year.name))) do
				if digits(month.name, 2) then
					for _, day in ipairs(entries(vim.fs.joinpath(root, year.name, month.name))) do
						if digits(day.name, 2) then
							directories[#directories + 1] = {
								path = vim.fs.joinpath(root, year.name, month.name, day.name),
								day = ("%s-%s-%s"):format(year.name, month.name, day.name),
							}
						end
					end
				end
			end
		end
	end

	local videos, seen = {}, {}
	for _, directory in ipairs(directories) do
		for _, entry in ipairs(entries(directory.path)) do
			local id, title = M.parse_name(entry.name)
			if id and not seen[id] and entry.kind ~= "directory" then
				local path = vim.fs.joinpath(directory.path, entry.name)
				local stat = vim.uv.fs_stat(path)
				if stat then
					seen[id] = true
					videos[#videos + 1] = {
						id = id,
						kind = kind == "audio" and "audio" or "video",
						title = title,
						path = path,
						size = stat.size,
						day = directory.day or os.date("%Y-%m-%d", stat.mtime.sec),
						time = stat.mtime.sec,
					}
				end
			end
		end
	end

	table.sort(videos, function(a, b)
		if a.day ~= b.day then
			return a.day > b.day
		end
		if a.time ~= b.time then
			return a.time > b.time
		end
		return a.title < b.title
	end)
	return videos
end

-- Returns the downloads of a kind keyed by id.
function M.by_id(kind)
	local found = {}
	for _, video in ipairs(M.scan(kind)) do
		found[video.id] = video
	end
	return found
end

-- Returns the folder a download of the kind, started at the given time, goes in.
function M.target_dir(time, kind)
	local root = M.root(kind)
	if not config.options.dated_folders then
		return root
	end
	return vim.fs.joinpath(root, os.date("%Y", time), os.date("%m", time), os.date("%d", time))
end

-- Returns how far a yt-dlp progress line has got, as a percentage, and the rest of the line, such
-- as "of 12.00MiB at 2.00MiB/s ETA 00:05". Returns nothing for a line without a percentage.
function M.parse_progress(line)
	if not line:match("^%[download%]") then
		return nil
	end
	local percent, rest = line:match("(%d+%.?%d*)%%(.*)$")
	if not percent then
		return nil
	end
	rest = rest:gsub("~%s*", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" %(frag.*$", "")
	return math.min(tonumber(percent), 100), rest
end

-- Returns a length in seconds as "m:ss" or "h:mm:ss", and an empty string when it is unknown.
function M.format_duration(seconds)
	if type(seconds) ~= "number" then
		return ""
	end
	seconds = math.floor(seconds + 0.5)
	local hours, minutes, rest = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60
	if hours > 0 then
		return ("%d:%02d:%02d"):format(hours, minutes, rest)
	end
	return ("%d:%02d"):format(minutes, rest)
end

-- Returns a size in bytes as a short text, such as "12M" or "1.4G".
function M.format_size(bytes)
	if bytes >= 1024 ^ 3 then
		return ("%.1fG"):format(bytes / 1024 ^ 3)
	end
	return ("%dM"):format(math.floor(bytes / 1024 ^ 2 + 0.5))
end

-- Deletes a download. Returns true, or nothing and the reason.
function M.delete(path)
	local ok, err = vim.uv.fs_unlink(path)
	if not ok then
		return nil, err
	end
	return true
end

return M
