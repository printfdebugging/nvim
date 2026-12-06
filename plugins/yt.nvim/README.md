# yt.nvim

> [!NOTE]
> I prefer to write code by hand, but I don't have the time for this one, so an
> LLM wrote it and I have not reviewed it line by line. It is a one-off personal
> tool. It has tests, I use it, and it works.
>
> I can't avoid YouTube, because a lot of useful things are only there, but its
> feed is predatory. The browser extensions that hide the feed get greedy after a
> point. So this plugin searches, downloads and plays, and shows nothing else.

![screenshot](assets/screenshot.png)

![thumbnail-preview-screenshot](assets/thumbnail-preview-screenshot.png)

Use YouTube for what you went there for, without its feed. yt.nvim searches
YouTube from Neovim, downloads the videos you choose, or their audio alone, and
keeps them in a library on disk to watch or listen to from there.

- **No feed.** There are no recommendations, no "up next" and no trending list.
  You see what you searched for, one page at a time, and more only when you ask
  for it.
- **Download first.** Videos and audio go into a download queue, which keeps
  running when Neovim closes and picks up again when it opens. They land in a
  library, grouped by the day they were fetched. Audio has a folder of its own,
  so it can grow into a music collection.
- **Your channels, by RSS.** The RSS pane lists the newest videos of the
  channels you list yourself, under the day each came out, newest first, from
  their RSS feeds. Nothing else
  is added to it, and Shorts are left out.
- **Calm by design.** Thumbnails are grey by default, and playing a video opens
  your player outside Neovim, with nothing queued after it.
- **No account.** It sends no cookies and needs no API key. yt-dlp does the
  talking to YouTube.

For a quick search and play in a picker, without downloads, see
[youtube.nvim](https://github.com/benomahony/youtube.nvim).

```
 Downloads  2   x remove  r retry s... | RSS  30   <CR> play  D downl...
    42% Interactive rebase   of 120MiB | 2026-12-06
        audio Lecture on sorting       | Channel  Git worktrees
 Videos  3      <CR> play  x delete | Audio  1    <CR> play  x delete
 2026-12-02                         | 2026-12-01
     41M Git bisect in practice     |      4M Lecture on recursion
                                    |
 Results  25  <CR> play  D downl... | Preview
   12:34 Git rebase explained       |
    8:02 Interactive rebase         |       grey thumbnail
    5:10 Rebase vs merge            |
                                    |
 Search
> git rebase                                                    1/25
```

`:Yt` opens a tab of its own. From the top, it holds the download queue with
the RSS feeds on its right, the library, the results, and a one line search prompt. The library has two halves:
the videos already downloaded on the left and the audio on the right, each
grouped by the day it was fetched. The thumbnail of the selected video, result
or download takes the right half of the results, and `p` hides it, so the
results take the whole width, or shows it again. Each line starts with the
length of a result, how far a download has got, or the size of a file on disk,
so the titles of all the lists line up. The colour of a title tells the state of
its download: green on disk, yellow downloading, dimmed waiting to download, red
failed. A result is green when its video or its audio is on disk.

The panes are ordinary windows. The cursor moves between them with `Ctrl-w` and
the usual keys, and each list has keys of its own, shown in its window bar.

- The tab stays open. `:Yt` from another tab goes back to it, and `:Yt` in it
  goes back to the tab before.
- Downloads run in processes of their own, so they keep going when Neovim
  closes. The queue is saved, and the next `:Yt` picks it up again: it follows a
  download that is still running, and starts the ones that were waiting. Waiting
  downloads start only while Neovim runs with the plugin loaded.
- A search returns one page of results. `r` in the results adds the next page.
  Nothing loads more by itself.
- The last search is saved too, and comes back when the view opens again.
- Thumbnails are fetched and handed to the terminal as soon as a search returns,
  so moving through the results shows each one at once. One curl fetches the
  thumbnails of a whole search over shared connections, and the first result
  gets a curl of its own, so it shows first. The library's thumbnails are
  fetched when the view opens.
- Playing a video opens the player in a window of its own, and the view stays.
  With mpv, audio opens a window too, with the thumbnail of its video in it, so
  `q` in that window stops it as it stops a video.

## Requirements

- Neovim 0.10 or later
- [yt-dlp](https://github.com/yt-dlp/yt-dlp), [mpv](https://mpv.io), curl 7.66
  or later (for `--parallel`), ImageMagick (`magick`) and `sh`
- For thumbnails: [snacks.nvim](https://github.com/folke/snacks.nvim) with its
  image module, in a terminal with the kitty graphics protocol, such as kitty,
  Ghostty, WezTerm or st with the graphics patch. Without them everything else
  works, and the preview stays empty.

Audio downloads also need ffmpeg, which moves the audio into its own file.

`:checkhealth yt` checks all of these.

## Installing

With lazy.nvim:

```lua
{
	"<you>/yt.nvim",
	cmd = "Yt",
	opts = {},
}
```

Without a plugin manager, put the folder on the runtimepath and call
`require("yt").setup()`.

## Using it

`:Yt` opens the view with the cursor in the results, and goes back to the tab
before when the view is the current tab. `s` goes to the search prompt, Enter
searches and comes back to the results, and Esc comes back without searching.
`/` is left alone, so it searches the text of a list as in any buffer.

| Where | Key | What it does |
| --- | --- | --- |
| Lists | `s` | Goes to the search prompt, at the end of the query |
| Lists | `/` | Neovim's own search, in the text of the list |
| Search | `Enter` | Goes back to the results, and searches when the query changed |
| Search | `Esc` | Goes back to the results, and puts the query back as it was |
| Search | `Ctrl-n`, `Ctrl-p`, `Down`, `Up` | Moves through the results |
| Results | `Enter` | Plays the result under the cursor |
| Results | `r` | Fetches the next page of results and adds it to the end of the list |
| Results | `D` | Downloads the video of the result under the cursor. It shows in the downloads, and in the videos once it is on disk |
| Results | `A` | Downloads the audio alone. It shows in the downloads, marked audio, and in the audio once it is on disk |
| Downloads | `x` or `d` | Takes the download out of the queue, and stops it |
| Downloads | `r` | Tries a failed download again |
| Results | `+` | Adds the channel of the result to the feeds file, once confirmed |
| RSS | `Enter` | Plays the video under the cursor |
| RSS | `D`, `A` | Downloads the video, or its audio alone, as in the results |
| RSS | `X` | Takes the channel of the video out of the feeds file, once confirmed. An entry that shares its line with more is left to you |
| RSS | `R` | Fetches the feeds again. They are also fetched by themselves every `feeds_refresh` minutes while the view is open |
| Videos, Audio | `Enter` | Plays the file |
| Videos, Audio | `x` | Deletes the file, once confirmed |
| Videos, Audio | `R` | Reads the download folders again |
| Lists | `p` | Hides the thumbnail in the results, or shows it again |
| Lists | `Tab`, `Shift-Tab` | Goes to the next or the previous pane |
| Lists | `q` | Closes the view |

A result whose video is already downloaded plays from disk. Closing the thumbnail hides
it, and closing any other pane closes the whole view.

## Options

These are the defaults:

```lua
require("yt").setup({
	-- How many results one search returns, and how many r in the results adds.
	results = 25,
	-- Where videos are saved. With dated_folders, each download goes in a YYYY/MM/DD folder
	-- under it, named after the day it was fetched.
	download_dir = "~/Videos/Youtube",
	-- Where audio is saved, in dated folders the same way.
	audio_dir = "~/Music/Youtube",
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
	thumbnail_dir = vim.fn.stdpath("cache") .. "/yt.nvim/thumbnails",
	grey_thumbnails = true,
	-- The download queue, its logs and the last search are kept here between sessions.
	state_dir = vim.fn.stdpath("data") .. "/yt.nvim",
	-- The channels whose RSS feeds the RSS pane lists, newest video first. Each is a handle such as
	-- "@name", the address of a channel, a channel id starting with UC, or the address of a feed.
	-- A channel lists its long videos, without the Shorts. A feed address is read as it is. An
	-- entry may also be a table { url = "@name", name = "Shown name" }, and its videos then show
	-- under that name.
	feeds = {},
	-- A Lua file that returns more entries for the RSS pane, as the feeds option takes them, or nil
	-- for none. ~ and environment variables such as $XDG_CONFIG_HOME in the path are expanded. The
	-- file is run again on every fetch, so R picks up a change to it. The channel ids found for the
	-- handles are kept beside it in feed-channels.json, so they can be kept with it.
	feeds_file = nil,
	-- How often the RSS feeds are fetched again while the view is open, in minutes. They are also
	-- fetched when the view opens, if the last fetch is older than that.
	feeds_refresh = 60,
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
			add_channel = "+", -- add the channel of the result to the feeds file, once confirmed
		},
		downloads = {
			remove = { "x", "d" }, -- take out of the queue, and stop the download
			retry = "r", -- try a failed download again
		},
		-- In the RSS pane.
		feeds = {
			play = "<CR>",
			download = "D", -- add the video to the downloads
			download_audio = "A", -- add the audio alone to the downloads
			reload = "R", -- fetch the feeds again
			remove_channel = "X", -- take the channel out of the feeds file, once confirmed
		},
		-- In both halves of the library: the videos and the audio.
		library = {
			play = "<CR>",
			delete = "x", -- delete the file, once confirmed
			reload = "R", -- read the download folders again
		},
	},
})
```

The highlight groups all start with `Yt` and link to the usual groups by default.
The colours of the titles are `YtSaved`, `YtDownloading`, `YtQueued` and
`YtFailed`, the progress of a download is `YtProgress`, and the channel in the
RSS pane is `YtChannel`.

## Limits

- Use one Neovim at a time for the queue. Two Neovims with the view open each
  keep their own copy of the queue and write it over the other's.
- `download_args` and `audio_args` must not change where yt-dlp saves (`-o`,
  `-P`). The plugin finds a finished download by the name it gave it.
- Audio is saved as Opus, the best stream YouTube has, in an `.opus` file. It
  plays in mpv, VLC and most players on Linux, macOS and Windows, but not in
  Apple's Music app. For that, set `audio_args` to
  `{ "-f", "bestaudio[ext=m4a]/bestaudio", "--embed-metadata" }`, which saves
  YouTube's AAC stream in an `.m4a` file instead.
- It has been tested on Linux. On other systems, following a download after a
  restart uses `ps`, which has not been tried.

## Tests

```sh
make test
```

Each spec runs in a Neovim of its own, without any configuration. The tests use
the stand-in programs in `tests/bin` instead of yt-dlp, mpv and curl, so they
need no network. They need Neovim, `sh` and ImageMagick.
