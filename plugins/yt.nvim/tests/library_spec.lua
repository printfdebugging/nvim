local h = require("helpers")
local library = require("yt.library")

describe("file names", function()
	it("a finished download gives its id and title", function()
		local id, title = library.parse_name("Git rebase explained [aaaaaaaaaa1].mp4")
		h.eq("aaaaaaaaaa1", id)
		h.eq("Git rebase explained", title)
	end)

	it("a title may hold brackets of its own", function()
		local id, title = library.parse_name("[Live] talk [x] [abc-DEF_123].webm")
		h.eq("abc-DEF_123", id)
		h.eq("[Live] talk [x]", title)
	end)

	it("a download still running is not a video yet", function()
		h.eq(nil, library.parse_name("Talk [aaaaaaaaaa1].mp4.part"))
		h.eq(nil, library.parse_name("Talk [aaaaaaaaaa1].f137.mp4"))
		h.eq(nil, library.parse_name("Talk [aaaaaaaaaa1].mp4.ytdl"))
	end)

	it("audio extracted by yt-dlp counts too", function()
		h.eq("aaaaaaaaaa1", library.parse_name("Talk [aaaaaaaaaa1].flac"))
		h.eq("aaaaaaaaaa1", library.parse_name("Talk [aaaaaaaaaa1].aac"))
	end)

	it("other files are not videos", function()
		h.eq(nil, library.parse_name("notes [aaaaaaaaaa1].txt"))
		h.eq(nil, library.parse_name("Talk.mp4"))
		h.eq(nil, library.parse_name("Talk [abc].mp4"))
	end)
end)

describe("progress lines", function()
	it("read the percentage and the rest", function()
		local percent, detail = library.parse_progress("[download]  23.4% of ~  10.00MiB at    1.23MiB/s ETA 00:09")
		h.eq(23.4, percent)
		h.eq("of 10.00MiB at 1.23MiB/s ETA 00:09", detail)
	end)

	it("drop the fragment count", function()
		local percent, detail = library.parse_progress("[download]   5.0% of ~ 300.00MiB at 3.00MiB/s ETA 01:30 (frag 3/60)")
		h.eq(5, percent)
		h.eq("of 300.00MiB at 3.00MiB/s ETA 01:30", detail)
	end)

	it("a line without a percentage is not progress", function()
		h.eq(nil, library.parse_progress("[download] Destination: Talk [aaaaaaaaaa1].mp4"))
		h.eq(nil, library.parse_progress("[youtube] aaaaaaaaaa1: Downloading webpage"))
	end)
end)

describe("formats", function()
	it("lengths read as minutes or hours", function()
		h.eq("0:59", library.format_duration(59))
		h.eq("12:34", library.format_duration(754.0))
		h.eq("1:02:05", library.format_duration(3725))
		h.eq("", library.format_duration(nil))
	end)

	it("sizes read in megabytes or gigabytes", function()
		h.eq("12M", library.format_size(12 * 1024 * 1024))
		h.eq("1.5G", library.format_size(1.5 * 1024 ^ 3))
	end)
end)

describe("the download folder", function()
	before_each(function()
		h.setup()
	end)

	it("lists the videos in dated folders and directly in it, newest day first", function()
		local root = require("yt.config").options.download_dir
		h.touch(vim.fs.joinpath(root, "2026", "11", "30", "Older [aaaaaaaaaa1].mp4"))
		h.touch(vim.fs.joinpath(root, "2026", "12", "02", "Newer [bbbbbbbbbb2].mkv"))
		h.touch(vim.fs.joinpath(root, "2026", "12", "02", "Running [ccccccccccc].mp4.part"))
		h.touch(vim.fs.joinpath(root, "Loose [ddddddddddd].webm"), os.time({ year = 2025, month = 1, day = 15, hour = 12 }))
		h.touch(vim.fs.joinpath(root, "notes", "Elsewhere [eeeeeeeeeee].mp4"))
		h.touch(vim.fs.joinpath(root, "thumbnails", "bbbbbbbbbb2.1280.png"))

		local videos = library.scan()
		h.eq(
			{ "bbbbbbbbbb2", "aaaaaaaaaa1", "ddddddddddd" },
			vim.tbl_map(function(video)
				return video.id
			end, videos)
		)
		h.eq(
			{ "2026-12-02", "2026-11-30", "2025-01-15" },
			vim.tbl_map(function(video)
				return video.day
			end, videos)
		)
		h.eq("Newer", videos[1].title)
	end)

	it("keeps the audio apart, in a folder of its own", function()
		local options = require("yt.config").options
		h.touch(vim.fs.joinpath(options.download_dir, "2026", "12", "02", "Talk [aaaaaaaaaa1].mp4"))
		h.touch(vim.fs.joinpath(options.audio_dir, "2026", "12", "01", "Song [bbbbbbbbbb2].m4a"))
		h.eq({ "aaaaaaaaaa1" }, vim.tbl_keys(library.by_id()))
		h.eq({ "bbbbbbbbbb2" }, vim.tbl_keys(library.by_id("audio")))
		h.eq("2026-12-01", library.scan("audio")[1].day)
	end)

	it("is empty when it does not exist", function()
		h.eq({}, library.scan())
	end)

	it("puts a download in the folder of its day", function()
		local root = require("yt.config").options.download_dir
		local time = os.time({ year = 2026, month = 3, day = 7, hour = 12 })
		h.eq(vim.fs.joinpath(root, "2026", "03", "07"), library.target_dir(time))
		h.eq(vim.fs.joinpath(require("yt.config").options.audio_dir, "2026", "03", "07"), library.target_dir(time, "audio"))
		require("yt.config").options.dated_folders = false
		h.eq(root, library.target_dir(time))
	end)
end)
