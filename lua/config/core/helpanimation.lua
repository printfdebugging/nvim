-- Plays the animated images of help files, GIF, WebP and AVIF, in the terminal. helpimages draws the
-- first frame of an image as it draws any other image. This module has ffmpeg write the frames at
-- the size of that image, and adds them to the image the terminal holds, which then plays them on
-- its own: nvim sends each frame once, by its file name.
--
-- An image whose frames would take more than max_bytes in the terminal stays on its first frame, and
-- so does every image without ffmpeg or over ssh, where each frame would go through the connection.

local M = {}

local max_rate = 15
local max_bytes = 200 * 1024 * 1024
-- The terminal reads each frame as it comes, so they go out a few at a time.
local batch = 5
local batch_pause = 20

local frames_dir = vim.fs.joinpath(vim.fn.stdpath("cache"), "help-images")

-- Whether a file is a GIF, or a WebP or an AVIF that moves, from its header: a flag in an extended
-- WebP, and the brand avis in the file type box of an AVIF. A GIF may still have a single frame.
function M.is_animated(path)
	local file = io.open(path, "rb")
	local data = file and file:read(1024)
	if file then
		file:close()
	end
	if not data or #data < 24 then
		return false
	end

	if data:sub(1, 3) == "GIF" then
		return true
	end
	if data:sub(1, 4) == "RIFF" and data:sub(9, 12) == "WEBP" then
		return data:sub(13, 16) == "VP8X" and math.floor(data:byte(21) / 2) % 2 == 1
	end
	local a, b, c, d = data:byte(1, 4)
	local box = ((a * 256 + b) * 256 + c) * 256 + d
	return data:sub(5, 8) == "ftyp" and data:sub(9, box):find("avis", 1, true) ~= nil
end

-- The index and the frame rate of the stream that moves. An AVIF has its first frame as a stream of
-- its own, beside the one with all the frames.
local function moving_stream(output)
	local ok, probe = pcall(vim.json.decode, output)
	local best, best_count, rate
	for _, stream in ipairs(ok and probe.streams or {}) do
		local count = tonumber(stream.nb_frames) or 0
		if not best or count > best_count then
			local over, under = (stream.avg_frame_rate or ""):match("^(%d+)/(%d+)$")
			best, best_count = stream.index, count
			rate = over and tonumber(under) > 0 and tonumber(over) / tonumber(under) or 0
		end
	end
	return best, rate and rate > 0 and math.min(rate, max_rate) or max_rate
end

-- The frames in a directory, { files, gap }, with the gap between two of them in milliseconds, which
-- the name of each file starts with. A directory without files is of an image that does not play.
local function read_frames(dir)
	local files = {}
	for name in vim.fs.dir(dir) do
		table.insert(files, vim.fs.joinpath(dir, name))
	end
	table.sort(files)
	local gap = files[1] and tonumber(vim.fs.basename(files[1]):match("^(%d+)%-"))
	return { files = gap and files or {}, gap = gap }
end

local waiting = {}
local running = false

-- Runs the next job. One image is written at a time.
local function next_job()
	local job = not running and table.remove(waiting, 1)
	if not job then
		return
	end
	running = true

	local partial = ("%s.%d.part"):format(job.target, vim.fn.getpid())
	local function finish(written)
		vim.schedule(function()
			if not written or not vim.uv.fs_rename(partial, job.target) then
				vim.fn.delete(partial, "rf")
			end
			running = false
			job.done(vim.uv.fs_stat(job.target) and read_frames(job.target) or { files = {} })
			next_job()
		end)
	end

	vim.fn.mkdir(partial, "p")
	local probe = { "ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "stream=index,nb_frames,avg_frame_rate", "-of", "json", job.path }
	vim.system(probe, {}, function(probed)
		local stream, rate = moving_stream(probed.stdout or "")
		if not stream then
			return finish(false)
		end

		-- One frame more than fit is asked for, which tells an image that is too long.
		local most = math.floor(max_bytes / (job.width * job.height * 4))
		local filter = ("fps=%.4f,scale=%d:%d"):format(rate, job.width, job.height)
		local name = ("%d-%%05d.png"):format(math.floor(1000 / rate + 0.5))
		local extract = { "ffmpeg", "-v", "error", "-nostdin", "-threads", "2", "-i", job.path, "-map", "0:" .. stream, "-vf", filter, "-frames:v", tostring(most + 1), partial .. "/" .. name }
		vim.system(extract, {}, function(result)
			vim.schedule(function()
				local count = #read_frames(partial).files
				if result.code == 0 and (count > most or count < 2) then
					vim.fn.delete(partial, "rf")
					vim.fn.mkdir(partial, "p")
				end
				finish(result.code == 0)
			end)
		end)
	end)
end

-- Sends a command of the graphics protocol. The action comes first, as st reads the keys in turn and
-- r, s and z mean something else before it knows the action. The request function of snacks writes
-- them in any order.
local function command(action, keys, data)
	local text = ("\27_Ga=%s,%s,q=2%s\27\\"):format(action, keys, data and ";" .. data or "")
	require("snacks.image.terminal").write(text)
end

-- Sends the frames after the first to the terminal and starts the image. It stops when the image
-- was deleted or sent anew in the meantime, which counts up img.help_sent.
local function send(img, frames)
	if #frames.files == 0 then
		return
	end
	local sent = img.help_sent
	local at = 2

	local function step()
		if not img.sent or img.help_sent ~= sent then
			return
		end
		for index = at, math.min(at + batch - 1, #frames.files) do
			command("f", ("i=%d,t=f,f=100,z=%d"):format(img.id, frames.gap), Snacks.util.base64(frames.files[index]))
		end
		at = at + batch
		if at <= #frames.files then
			vim.defer_fn(step, batch_pause)
			return
		end
		command("a", ("i=%d,r=1,z=%d"):format(img.id, frames.gap))
		command("a", ("i=%d,s=3,v=1"):format(img.id))
	end
	step()
end

-- The images this module plays.
local playing = {}

-- Deletes an image from the terminal with all its frames, which are too much to keep for an image
-- out of sight. The image is sent again when snacks next places it.
local function release(img)
	if img.sent then
		command("d", ("d=I,i=%d"):format(img.id))
		img.sent = false
	end
end

local function in_a_window(img)
	for _, placement in pairs(img.placements) do
		if #vim.fn.win_findbuf(placement.buf) > 0 then
			return true
		end
	end
	return false
end

local group = vim.api.nvim_create_augroup("help_animation", { clear = true })

vim.api.nvim_create_autocmd("BufWinLeave", {
	group = group,
	callback = vim.schedule_wrap(function()
		for img in pairs(playing) do
			if not in_a_window(img) then
				release(img)
			end
		end
	end),
})

vim.api.nvim_create_autocmd("BufWinEnter", {
	group = group,
	callback = vim.schedule_wrap(function(event)
		for img in pairs(playing) do
			for _, placement in pairs(img.sent and {} or img.placements) do
				if placement.buf == event.buf then
					placement._state = nil
					placement:update()
				end
			end
		end
	end),
})

-- Plays an image that snacks draws from the file at path, once snacks has sent it and each time it
-- sends it again.
function M.play(img, path)
	if img.help_sent or require("snacks.image.terminal").env().remote or not M.is_animated(path) then
		return
	end
	if vim.fn.executable("ffmpeg") == 0 or vim.fn.executable("ffprobe") == 0 then
		return
	end
	img.help_sent = 0
	playing[img] = true

	local function start()
		img.help_sent = img.help_sent + 1
		local sent = img.help_sent
		local size = Snacks.image.util.dim(img.file)
		local stat = vim.uv.fs_stat(path)
		if not stat then
			return
		end
		local name = ("%s-%dx%d.frames"):format(vim.fn.sha256(path .. stat.mtime.sec .. stat.size):sub(1, 16), size.width, size.height)
		local target = vim.fs.joinpath(frames_dir, name)
		if vim.uv.fs_stat(target) then
			return send(img, read_frames(target))
		end
		table.insert(waiting, {
			path = path,
			target = target,
			width = size.width,
			height = size.height,
			done = function(frames)
				if img.help_sent == sent then
					send(img, frames)
				end
			end,
		})
		next_job()
	end

	local class = getmetatable(img).__index
	img.on_send = function(self)
		class.on_send(self)
		start()
	end
	img.del = function(self, pid)
		class.del(self, pid)
		if not next(self.placements) then
			release(self)
		end
	end
	if img.sent then
		start()
	end
end

return M
