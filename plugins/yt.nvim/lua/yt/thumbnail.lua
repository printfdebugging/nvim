-- Thumbnails: fetched once per video and kept as 1280x720 PNG files, grey unless asked otherwise.
--
-- Thumbnails asked for in the same moment, such as those of a whole search, are fetched by one
-- curl, which shares its connections between them. Each video is asked for in two sizes at once:
-- the largest, which not every video has, and a medium one, which nearly every video has. So
-- nothing waits for a missing size before it asks for the next one. The best size that came is
-- turned into a PNG as soon as it is known, with as many conversions at a time as the machine has
-- processors.

local config = require("yt.config")

local M = {}

-- The sizes asked for, best first. The medium size is 4:3 with bars above and below, which filling
-- 1280x720 from the middle crops off. 1280x720 is larger than most preview boxes, because a
-- picture is drawn smaller to fit its box but never larger.
M.sizes = { "maxresdefault", "hqdefault" }

-- At most this many videos go to one curl, which keeps its command line short.
M.batch = 50

local callbacks = {} -- id -> the functions to call when its thumbnail is ready
local gathering = {} -- ids asked for in this moment, fetched together
local gather_scheduled = false
local conversions = {} -- downloaded pictures waiting to be turned into PNG files
local converting = 0
local processors = vim.uv.available_parallelism and vim.uv.available_parallelism() or 4

function M.path(id)
	-- A grey thumbnail and a colour one have names of their own, so turning grey_thumbnails on or
	-- off takes effect for thumbnails fetched before.
	local kind = config.options.grey_thumbnails and "grey" or "colour"
	return vim.fs.joinpath(config.options.thumbnail_dir, ("%s.1280.%s.png"):format(id, kind))
end

local function exists(path)
	local stat = vim.uv.fs_stat(path)
	return stat ~= nil and stat.size > 0
end

local function finish(id, path)
	local list = callbacks[id] or {}
	callbacks[id] = nil
	for _, callback in ipairs(list) do
		callback(path)
	end
end

local function remove_all(paths)
	for _, path in ipairs(paths) do
		vim.uv.fs_unlink(path)
	end
end

local next_conversion

-- Turns a downloaded picture into the PNG file of its video. The PNG is written with the fastest
-- compression, which takes half the time of the default for a file a quarter larger.
local function convert(job)
	local options = config.options
	local target = M.path(job.id)
	local converted = ("%s.%d.png"):format(target, vim.uv.os_getpid())
	local magick = { options.commands.magick, job.source }
	if options.grey_thumbnails then
		vim.list_extend(magick, { "-colorspace", "Gray" })
	end
	vim.list_extend(magick, {
		"-resize",
		"1280x720^",
		"-gravity",
		"center",
		"-extent",
		"1280x720",
		"-define",
		"png:compression-level=1",
		"png:" .. converted,
	})
	local function done(ok)
		remove_all(job.downloads)
		vim.uv.fs_unlink(converted)
		vim.schedule(function()
			converting = converting - 1
			finish(job.id, ok and target or nil)
			next_conversion()
		end)
	end
	local started = pcall(vim.system, magick, {}, function(result)
		done(result.code == 0 and vim.uv.fs_rename(converted, target) ~= nil)
	end)
	if not started then
		done(false)
	end
end

next_conversion = function()
	while converting < processors and #conversions > 0 do
		converting = converting + 1
		convert(table.remove(conversions, 1))
	end
end

-- Downloads every size of a batch of videos with one curl. curl reports each download as it ends,
-- and a video is converted as soon as its best size is known: when the largest size arrives, or
-- when the medium size arrives and the largest has turned out to be missing.
local function fetch(ids)
	local options = config.options
	local dir = options.thumbnail_dir
	vim.fn.mkdir(dir, "p")
	-- With --parallel, a size that is missing leaves no file, and the other downloads go on.
	local command = {
		options.commands.curl,
		"-sSL",
		"-f",
		"--parallel",
		"--parallel-max",
		"50",
		"--max-time",
		"20",
		"--write-out",
		"%{filename_effective} %{http_code}\\n",
	}
	local videos = {} -- id -> { paths = the file of each size, results = whether each size came }
	local by_path = {} -- file -> its video and the place of its size in M.sizes
	for _, id in ipairs(ids) do
		videos[id] = { paths = {}, results = {} }
		for place, size in ipairs(M.sizes) do
			local path = vim.fs.joinpath(dir, (".%s.%s.%d.jpg"):format(id, size, vim.uv.os_getpid()))
			videos[id].paths[place] = path
			by_path[path] = { id = id, place = place }
			vim.list_extend(command, { "-o", path, ("https://i.ytimg.com/vi/%s/%s.jpg"):format(id, size) })
		end
	end

	-- Starts the conversion of a video once its best size is known, or gives up on it once every
	-- size is missing. ended is whether curl has ended, when every size is known.
	local function decide(id, ended)
		local video = videos[id]
		if not video or video.decided then
			return
		end
		for place = 1, #M.sizes do
			local came = video.results[place]
			if came == nil and ended then
				came = exists(video.paths[place])
			end
			if came then
				video.decided = true
				table.insert(conversions, { id = id, source = video.paths[place], downloads = video.paths })
				next_conversion()
				return
			elseif came == nil then
				-- A better size may still come.
				return
			end
		end
		video.decided = true
		remove_all(video.paths)
		finish(id, nil)
	end

	local pending = ""
	local function read(_, data)
		if not data then
			return
		end
		pending = pending .. data
		local lines = {}
		for line in pending:gmatch("([^\n]*)\n") do
			lines[#lines + 1] = line
		end
		pending = pending:match("[^\n]*$")
		vim.schedule(function()
			for _, line in ipairs(lines) do
				local path, code = line:match("^(.*) (%d+)$")
				local entry = path and by_path[path]
				if entry then
					videos[entry.id].results[entry.place] = code == "200" and exists(path)
					decide(entry.id, false)
				end
			end
		end)
	end

	local function ended()
		for _, id in ipairs(ids) do
			decide(id, true)
		end
	end
	local started = pcall(vim.system, command, { stdout = read }, function()
		vim.schedule(ended)
	end)
	if not started then
		ended()
	end
end

-- The first video asked for is usually the one on screen, such as the top result of a search. It
-- gets a curl of its own, so it does not share the connection with the rest, and comes first.
local function fetch_gathered()
	gather_scheduled = false
	local ids = gathering
	gathering = {}
	if #ids == 0 then
		return
	end
	fetch({ ids[1] })
	for first = 2, #ids, M.batch do
		fetch(vim.list_slice(ids, first, first + M.batch - 1))
	end
end

-- Calls back with the path of the thumbnail of a video, or with nothing when there is none. The
-- videos asked for before Neovim next waits for input are fetched together, and a video asked for
-- twice while it is being fetched is fetched once.
function M.get(id, callback)
	local path = M.path(id)
	if exists(path) then
		callback(path)
		return
	end
	if callbacks[id] then
		table.insert(callbacks[id], callback)
		return
	end
	callbacks[id] = { callback }
	table.insert(gathering, id)
	if not gather_scheduled then
		gather_scheduled = true
		vim.schedule(fetch_gathered)
	end
end

return M
