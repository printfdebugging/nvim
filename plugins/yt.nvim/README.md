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
YouTube from Neovim, downloads the videos you choose, and keeps them in a library
on disk to watch from there.

- **No feed.** There are no recommendations, no "up next" and no trending list.
  You see what you searched for, one page at a time, and more only when you ask
  for it.
- **Download first.** Videos go into a download queue, which keeps running when
  Neovim closes and picks up again when it opens. They land in a library,
  grouped by the day they were fetched.
- **Calm by design.** Thumbnails are grey by default, and playing a video opens
  your player outside Neovim, with nothing queued after it.
- **No account.** It sends no cookies and needs no API key. yt-dlp does the
  talking to YouTube.

For a quick search and play in a picker, without downloads, see
[youtube.nvim](https://github.com/benomahony/youtube.nvim).

```
 Downloads  1     x remove  r retry | Preview
    42% Interactive re... of 120MiB |
                                    |
 Library  3          <CR> play  x   |
2026-12-02                          |       grey thumbnail
    41M Git bisect in practice      |
                                    |
 Results  25   <CR> play  D down... |
  12:34 Git rebase explained        |
   8:02 Interactive rebase          |
   5:10 Rebase vs merge             |
                                    |
 Search                             |
> git rebase                   1/25 |
```

`:Yt` opens a tab of its own. One column holds, from the top, the download
queue, the videos already downloaded (grouped by the day they were fetched), the
results, and a one line search prompt. The thumbnail of the selected video fills
the right half, and `p` hides it, so the lists take the whole width, or shows it
again. Each line starts with the length of a result, how far a download has
got, or the size of a video on disk, so the titles of all three lists line up.
The colour of a title tells the state of its video: green on disk, yellow
downloading, dimmed waiting to download, red failed.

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

## Requirements

- Neovim 0.10 or later
- [yt-dlp](https://github.com/yt-dlp/yt-dlp), [mpv](https://mpv.io), curl 7.66
  or later (for `--parallel`), ImageMagick (`magick`) and `sh`
- For thumbnails: [snacks.nvim](https://github.com/folke/snacks.nvim) with its
  image module, in a terminal with the kitty graphics protocol, such as kitty,
  Ghostty, WezTerm or st with the graphics patch. Without them everything else
  works, and the preview stays empty.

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
| Results | `D` | Downloads the result under the cursor. It shows in the downloads, and in the library once it is on disk |
| Downloads | `x` or `d` | Takes the download out of the queue, and stops it |
| Downloads | `r` | Tries a failed download again |
| Library | `Enter` | Plays the video |
| Library | `x` | Deletes the video, once confirmed |
| Library | `R` | Reads the download folder again |
| Lists | `p` | Hides the thumbnail, or shows it again |
| Lists | `Tab`, `Shift-Tab` | Goes to the next or the previous pane |
| Lists | `q` | Closes the view |

A video that is already downloaded plays from disk. Closing the thumbnail hides
it, and closing any other pane closes the whole view.

## Options

These are the defaults:

```lua
require("yt").setup({
	-- How many results one search returns, and how many r in the results adds.
	results = 25,
	-- Where downloads are saved. With dated_folders, each download goes in a YYYY/MM/DD folder
	-- under it, named after the day it was fetched.
	download_dir = "~/Videos/Youtube",
	dated_folders = true,
	-- How many downloads run at the same time. The rest wait in the queue.
	parallel_downloads = 1,
	-- A cookies.txt file for yt-dlp, or nil for none. A command that fails with the cookies is
	-- tried once more without them.
	cookies = nil,
	-- Extra arguments for every download, such as { "-f", "bestvideo[height<=1080]+bestaudio" }.
	download_args = {},
	-- Thumbnails are kept here, one PNG file for each video. With grey_thumbnails, they are grey.
	thumbnail_dir = vim.fn.stdpath("cache") .. "/yt.nvim/thumbnails",
	grey_thumbnails = true,
	-- The download queue, its logs and the last search are kept here between sessions.
	state_dir = vim.fn.stdpath("data") .. "/yt.nvim",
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
		-- In the results, the downloads, the library and the thumbnail, in normal mode.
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
			download = "D", -- add to the downloads
			more = "r", -- add the next page of results to the end
		},
		downloads = {
			remove = { "x", "d" }, -- take out of the queue, and stop the download
			retry = "r", -- try a failed download again
		},
		library = {
			play = "<CR>",
			delete = "x", -- delete the file, once confirmed
			reload = "R", -- read the download folder again
		},
	},
})
```

The highlight groups all start with `Yt` and link to the usual groups by default.
The colours of the titles are `YtSaved`, `YtDownloading`, `YtQueued` and
`YtFailed`, and the progress of a download is `YtProgress`.

## Limits

- Use one Neovim at a time for the queue. Two Neovims with the view open each
  keep their own copy of the queue and write it over the other's.
- `download_args` must not change where yt-dlp saves (`-o`, `-P`). The plugin
  finds a finished download by the name it gave it.
- It has been tested on Linux. On other systems, following a download after a
  restart uses `ps`, which has not been tried.

## Tests

```sh
make test
```

Each spec runs in a Neovim of its own, without any configuration. The tests use
the stand-in programs in `tests/bin` instead of yt-dlp, mpv and curl, so they
need no network. They need Neovim, `sh` and ImageMagick.
