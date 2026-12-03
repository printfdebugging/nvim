-- :checkhealth yt

local M = {}

function M.check()
	local config = require("yt.config").options
	vim.health.start("yt.nvim")
	local needed = {
		{ "yt_dlp", "searching and downloading" },
		{ "player", "playing" },
		{ "curl", "fetching thumbnails" },
		{ "magick", "turning thumbnails into PNG files" },
	}
	for _, entry in ipairs(needed) do
		local command = config.commands[entry[1]]
		if vim.fn.executable(command) == 1 then
			vim.health.ok(("%s, for %s"):format(command, entry[2]))
		else
			vim.health.error(("%s is not installed. It is needed for %s."):format(command, entry[2]))
		end
	end
	if vim.fn.executable("ffmpeg") == 1 then
		vim.health.ok("ffmpeg, for audio downloads")
	else
		vim.health.warn("ffmpeg is not installed. yt-dlp needs it to save audio in a file of its own.")
	end
	if vim.fn.executable("sh") ~= 1 then
		vim.health.error("sh is not installed. Downloads run in it.")
	end

	if require("yt.image").available() then
		vim.health.ok("Thumbnails are drawn through snacks.nvim")
	else
		vim.health.warn("Thumbnails are not drawn. They need snacks.nvim and a terminal with the kitty graphics protocol.")
	end

	if config.cookies then
		if vim.uv.fs_access(config.cookies, "R") then
			vim.health.ok("Cookies: " .. config.cookies)
		else
			vim.health.warn("The cookies file cannot be read: " .. config.cookies)
		end
	end
	for _, entry in ipairs({ { "download_dir", "videos" }, { "audio_dir", "audio" }, { "thumbnail_dir", "thumbnails" }, { "state_dir", "the queue and the last search" } }) do
		local dir = config[entry[1]]
		vim.fn.mkdir(dir, "p")
		if vim.fn.filewritable(dir) == 2 then
			vim.health.ok(("%s: %s"):format(entry[2], dir))
		else
			vim.health.error(("%s cannot be written: %s"):format(entry[1], dir))
		end
	end
end

return M
