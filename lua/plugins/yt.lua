local yt_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "yt.nvim")

-- yt.nvim searches YouTube, downloads and plays videos, without the site and its feed. It saves to
-- the same folders as the yt program, so both see the same downloads. It sends no cookies, so
-- YouTube sees no account. The thumbnails are drawn by the image module of snacks.nvim.
--
-- Every option is written out below at its default value, so the whole setup can be read here.
return {
	dir = yt_dir,
	cmd = "Yt",
	-- <leader>y alone copies to the clipboard in visual mode only, so this does not wait on it.
	keys = {
		{ "<leader>yt", "<cmd>Yt<cr>", mode = "n", desc = "YouTube: open the view, or go back from it" },
	},
	config = function()
		require("yt").setup({
			-- How many results one search returns, and how many r in the results adds.
			results = 25,
			-- Videos go here, each in a YYYY/MM/DD folder of the day it was fetched.
			download_dir = "~/drive/data/videos/youtube",
			-- Audio goes here, in dated folders the same way.
			audio_dir = "~/drive/data/audio/youtube",
			dated_folders = true,
			parallel_downloads = 1,
			-- No cookies: YouTube sees no account.
			cookies = nil,
			download_args = {},
			-- The best audio stream, Opus on YouTube, moved into an .opus file without encoding it
			-- again, with the title and the channel in its tags.
			audio_args = { "-f", "bestaudio", "-x", "--audio-format", "opus", "--embed-metadata" },
			-- Thumbnails, next to the videos. The library does not list this folder.
			thumbnail_dir = "~/drive/data/videos/youtube/thumbnails",
			grey_thumbnails = true,
			-- The queue, the last search and the download logs.
			state_dir = vim.fs.joinpath(vim.fn.stdpath("data"), "yt.nvim"),
			-- The channels of the RSS pane, as @handle, channel address or UC... id.
			feeds = {},
			-- A Lua file returning more channels, as feeds takes them. ~ and $VARIABLES are expanded.
			feeds_file = "$FEEDS_FILEPATH",
			-- Fetch the feeds again every this many minutes while the view is open.
			feeds_refresh = 60,
			-- Whether the thumbnail shows the first time. p shows or hides it, and the choice is kept.
			preview = true,
			close_on_play = false,
			commands = {
				yt_dlp = "yt-dlp",
				player = "mpv",
				curl = "curl",
				magick = "magick",
			},
			-- Each action takes one key, a list of keys, or false for none.
			keys = {
				-- In the results, the downloads, the videos, the audio and the thumbnail.
				lists = {
					search = "s",
					next_pane = "<Tab>",
					previous_pane = "<S-Tab>",
					close = "q",
					toggle_preview = "p",
				},
				prompt = {
					submit = "<CR>",
					cancel = "<Esc>",
					next = { "<C-n>", "<Down>" },
					previous = { "<C-p>", "<Up>" },
					next_pane = "<Tab>",
					previous_pane = "<S-Tab>",
					close = "q",
				},
				results = {
					play = "<CR>",
					download = "D",
					download_audio = "A",
					more = "r",
					add_channel = "+",
				},
				downloads = {
					remove = { "x", "d" },
					retry = "r",
				},
				feeds = {
					play = "<CR>",
					download = "D",
					download_audio = "A",
					reload = "R",
					remove_channel = "X",
				},
				-- In both halves of the library: the videos and the audio.
				library = {
					play = "<CR>",
					delete = "x",
					reload = "R",
				},
			},
		})
	end,
}
