-- The options of yt.nvim. setup() merges the options it is given over these defaults.

local M = {}

---@class yt.Config
M.defaults = {
	-- How many results one search returns, and how many r in the results adds.
	results = 25,
	-- Where videos are saved. With dated_folders, each download goes in a YYYY/MM/DD folder
	-- under it, named after the day it was fetched.
	download_dir = vim.fs.joinpath(vim.env.HOME or "~", "Videos", "Youtube"),
	-- Where audio is saved, in dated folders the same way.
	audio_dir = vim.fs.joinpath(vim.env.HOME or "~", "Music", "Youtube"),
	dated_folders = true,
	-- How many downloads run at the same time. The rest wait in the queue.
	parallel_downloads = 1,
	-- A cookies.txt file for yt-dlp, or nil for none. A command that fails with the cookies is
	-- tried once more without them.
	cookies = nil,
	-- Extra arguments for every video download, such as
	-- { "-f", "bestvideo[height<=1080]+bestaudio" }.
	download_args = {},
	-- The arguments for every audio download. The default takes the best audio stream, which on
	-- YouTube is Opus, and moves it into an .opus file without encoding it again. The title and
	-- the channel go into its tags.
	audio_args = { "-f", "bestaudio", "-x", "--audio-format", "opus", "--embed-metadata" },
	-- Thumbnails are kept here, one PNG file for each video. With grey_thumbnails, they are grey.
	thumbnail_dir = vim.fs.joinpath(vim.fn.stdpath("cache"), "yt.nvim", "thumbnails"),
	grey_thumbnails = true,
	-- The download queue, its logs and the last search are kept here between sessions.
	state_dir = vim.fs.joinpath(vim.fn.stdpath("data"), "yt.nvim"),
	-- Whether the thumbnail shows the first time the view opens. p shows or hides it, and the
	-- choice is kept for the next session.
	preview = true,
	-- Whether playing a video also closes the view. The player opens in a window of its own either way.
	close_on_play = false,
	-- The programs that are run. Each is a command name or a full path.
	commands = {
		yt_dlp = "yt-dlp",
		-- The player gets the file of a downloaded video, or the address of any other. "xdg-open"
		-- plays files in the default player, but hands addresses to the web browser.
		player = "mpv",
		curl = "curl",
		magick = "magick",
	},
	-- The keys of each pane. Each action takes one key, a list of keys, or false for none. A list
	-- replaces the default list. The window bar of each pane shows the first key of each action.
	keys = {
		-- In the results, the downloads, the videos, the audio and the thumbnail, in normal mode.
		lists = {
			-- Go to the search prompt. / is left to Neovim, to search the text of a list.
			search = "s",
			next_pane = "<Tab>",
			previous_pane = "<S-Tab>",
			close = "q", -- close the view
			toggle_preview = "p", -- show or hide the thumbnail
		},
		-- In the search prompt. cancel works in insert mode, close in normal mode, and the others in
		-- both.
		prompt = {
			submit = "<CR>", -- go back to the results, and search when the query changed
			cancel = "<Esc>", -- go back to the results, and put the query back as it was
			next = { "<C-n>", "<Down>" }, -- select the next result
			previous = { "<C-p>", "<Up>" }, -- select the result before
			next_pane = "<Tab>",
			previous_pane = "<S-Tab>",
			close = "q",
		},
		results = {
			play = "<CR>",
			download = "D", -- add the video to the downloads
			download_audio = "A", -- add the audio alone to the downloads
			more = "r", -- add the next page of results to the end
		},
		downloads = {
			remove = { "x", "d" }, -- take out of the queue, and stop the download
			retry = "r", -- try a failed download again
		},
		-- In both halves of the library: the videos and the audio.
		library = {
			play = "<CR>",
			delete = "x", -- delete the file, once confirmed
			reload = "R", -- read the download folders again
		},
	},
}

---@type yt.Config
M.options = vim.deepcopy(M.defaults)

-- Puts the keys given over the default keys. A key given as a list replaces the default list
-- whole, where a deep merge would mix the two lists place by place.
local function merge_keys(given)
	local keys = vim.deepcopy(M.defaults.keys)
	for pane, actions in pairs(given or {}) do
		if not keys[pane] or type(actions) ~= "table" then
			vim.notify(("yt.nvim: there is no pane called %s in keys"):format(pane), vim.log.levels.WARN)
		else
			for action, value in pairs(actions) do
				if keys[pane][action] == nil then
					vim.notify(("yt.nvim: there is no action %s in keys.%s"):format(action, pane), vim.log.levels.WARN)
				else
					keys[pane][action] = value
				end
			end
		end
	end
	return keys
end

-- Returns the keys of an action as a list, which is empty when the action has none.
function M.key_list(value)
	if value == false or value == nil then
		return {}
	elseif type(value) == "string" then
		return { value }
	end
	return value
end

function M.setup(options)
	options = options or {}
	for name in pairs(options) do
		if M.defaults[name] == nil and name ~= "cookies" then
			vim.notify(("yt.nvim: there is no option called %s"):format(name), vim.log.levels.WARN)
		end
	end
	M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), options)
	M.options.keys = merge_keys(options.keys)
	-- A list of arguments given replaces the default list whole, as a list of keys does.
	for _, key in ipairs({ "download_args", "audio_args" }) do
		if options[key] then
			M.options[key] = vim.deepcopy(options[key])
		end
	end
	for _, key in ipairs({ "download_dir", "audio_dir", "thumbnail_dir", "state_dir", "cookies" }) do
		-- A path is made absolute, so it does not follow the current directory.
		if M.options[key] then
			M.options[key] = (vim.fn.fnamemodify(vim.fs.normalize(M.options[key]), ":p"):gsub("/$", ""))
		end
	end
	return M.options
end

return M
