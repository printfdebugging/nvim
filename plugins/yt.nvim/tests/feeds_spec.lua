local h = require("helpers")
local config = require("yt.config")
local feeds = require("yt.feeds")

local function read(path)
	local file = assert(io.open(path, "r"))
	local text = file:read("*a")
	file:close()
	return text
end

describe("a feed", function()
	it("gives each video its id, its title with the XML entities read, its channel and its date", function()
		h.setup()
		local items = feeds.parse(read(vim.fs.joinpath(h.fixtures, "feed.xml")))
		h.eq(2, #items)
		h.eq("feedvideo01", items[1].id)
		h.eq("Rebasing & merging \u{2013} part 2", items[1].title)
		h.eq("Stub channel", items[1].channel)
		h.eq("2026-12-04T10:00:00+00:00", items[1].published)
	end)

	it("tells the day a video came out, in the local time zone", function()
		local published = feeds.timestamp("2026-12-04T10:00:00+00:00")
		h.eq(os.time({ year = 2026, month = 12, day = 4, hour = 10, isdst = false }) + os.difftime(os.time(), os.time(os.date("!*t"))), published)
		h.eq(os.date("%Y-%m-%d", published), feeds.day("2026-12-04T10:00:00+00:00"))
	end)
end)

describe("the channels", function()
	it("give the feed of their long uploads, without the Shorts, and a feed address is kept", function()
		h.setup()
		local long_uploads = "https://www.youtube.com/feeds/videos.xml?playlist_id=UULFabc"
		h.eq(long_uploads, feeds.feed_url("UCabc"))
		h.eq(long_uploads, feeds.feed_url("https://www.youtube.com/channel/UCabc"))
		local whole_channel = "https://www.youtube.com/feeds/videos.xml?channel_id=UCabc"
		h.eq(whole_channel, feeds.feed_url(whole_channel))
		h.eq(nil, feeds.feed_url("@someone"), "a handle is looked up first")
	end)

	it("given by a handle are looked up once, and kept for the next session", function()
		h.setup({ feeds = { "@stub" } })
		h.await(feeds.fetch)
		h.eq(2, #feeds.state.items)
		h.ok(h.read_lines(vim.env.YT_STUB_CURL_LOG)[1]:find("playlist_id=UULFstubstub", 1, true))
		local calls = #h.read_lines(vim.env.YT_STUB_CALLS)
		feeds._reset()
		h.await(feeds.fetch)
		h.eq(calls, #h.read_lines(vim.env.YT_STUB_CALLS), "yt-dlp is not asked again")
	end)

	it("that fail are reported, and the others still list their videos", function()
		h.setup({ feeds = { "UCgood", "UCbad" } })
		vim.env.YT_STUB_MISSING = "UULFbad"
		h.await(feeds.fetch)
		h.eq(2, #feeds.state.items)
		h.eq(1, #feeds.state.errors)
		h.ok(feeds.state.errors[1]:find("UCbad", 1, true))
	end)

	it("keep their videos on disk, newest first, for the next session", function()
		h.setup({ feeds = { "UCone" } })
		h.await(feeds.fetch)
		feeds._reset()
		feeds.load()
		h.eq("feedvideo01", feeds.state.items[1].id)
		h.ok(not feeds.stale(), "they were fetched a moment ago")
	end)
end)

describe("the feeds file", function()
	it("adds its channels to those of the option, and its path may name an environment variable", function()
		local dir = h.setup({ feeds = { "UCone" } })
		local path = vim.fs.joinpath(dir, "feeds.lua")
		local file = assert(io.open(path, "w"))
		file:write('return { "@stub", "UCone", { url = " UCtwo ", name = "Second" } }\n')
		file:close()
		vim.env.YT_TEST_DIR = dir
		config.options.feeds_file = "$YT_TEST_DIR/feeds.lua"
		h.eq(path, feeds.file_path(), "the environment variable is expanded")
		h.eq({ { source = "UCone" }, { source = "@stub" }, { source = "UCtwo", name = "Second" } }, feeds.channels({}))
	end)

	it("shows the videos of a channel under the name given to it", function()
		local dir = h.setup()
		local path = vim.fs.joinpath(dir, "feeds.lua")
		local file = assert(io.open(path, "w"))
		file:write('return { { url = "https://www.youtube.com/feeds/videos.xml?playlist_id=UULFone", name = "Stub (English)" } }\n')
		file:close()
		config.options.feeds_file = path
		h.await(feeds.fetch)
		h.eq({}, feeds.state.errors)
		h.eq("Stub (English)", feeds.state.items[1].channel)
		h.ok(h.read_lines(vim.env.YT_STUB_CURL_LOG)[1]:find("playlist_id=UULFone$"), "the feed address is fetched as it is")
	end)

	it("that cannot be read is reported", function()
		h.setup({ feeds_file = "/nonexistent/feeds.lua" })
		h.await(feeds.fetch)
		h.ok(feeds.state.errors[1]:find("/nonexistent/feeds.lua", 1, true))
	end)

	it("with a mistake in it is reported", function()
		local dir = h.setup()
		local path = vim.fs.joinpath(dir, "feeds.lua")
		local file = assert(io.open(path, "w"))
		file:write("return {\n")
		file:close()
		config.options.feeds_file = path
		local errors = {}
		h.eq({}, feeds.channels(errors))
		h.ok(errors[1]:find("feeds.lua", 1, true), errors[1])
	end)
	it("keeps the channel ids of its handles beside it, to be kept with it", function()
		local dir = h.setup()
		local folder = vim.fs.joinpath(dir, "config")
		vim.fn.mkdir(folder, "p")
		local path = vim.fs.joinpath(folder, "feeds.lua")
		local file = assert(io.open(path, "w"))
		file:write('return { "@stub" }\n')
		file:close()
		config.options.feeds_file = path
		h.await(feeds.fetch)
		h.ok(h.exists(vim.fs.joinpath(folder, "feed-channels.json")), "the ids are beside the feeds file")
		h.ok(not h.exists(vim.fs.joinpath(config.options.state_dir, "feed-channels.json")), "and not in state_dir")
	end)
end)

describe("adding and removing a channel", function()
	local function feeds_file(text)
		local dir = h.setup()
		local path = vim.fs.joinpath(dir, "feeds.lua")
		if text then
			local file = assert(io.open(path, "w"))
			file:write(text)
			file:close()
		end
		config.options.feeds_file = path
		return path
	end

	local function read(path)
		return table.concat(h.read_lines(path), "\n")
	end

	it("adds the feed of the long uploads before the last }, and keeps the rest of the file", function()
		local path = feeds_file('-- mine\nreturn {\n\t"@stub", -- a friend\n}\n')
		h.ok(feeds.add_channel("UCnew", 'New "channel"'))
		h.eq('-- mine\nreturn {\n\t"@stub", -- a friend\n\t{ url = "https://www.youtube.com/feeds/videos.xml?playlist_id=UULFnew", name = "New \\"channel\\"" },\n}', read(path))
		h.eq('New "channel"', feeds.channels({})[2].name)
	end)

	it("makes the feeds file when there is none yet", function()
		local path = feeds_file()
		h.ok(feeds.add_channel("UCnew", "New"))
		h.eq({ { source = "https://www.youtube.com/feeds/videos.xml?playlist_id=UULFnew", name = "New" } }, feeds.channels({}))
		h.ok(h.exists(path))
	end)

	it("adds nothing for a channel that is in the feeds already", function()
		feeds_file('return { "UCnew" }\n')
		local ok, err = feeds.add_channel("UCnew", "New")
		h.eq(nil, ok)
		h.eq("already in the feeds", err)
	end)

	it("needs a feeds file to add to", function()
		h.setup()
		local ok, err = feeds.add_channel("UCnew", "New")
		h.eq(nil, ok)
		h.ok(err:find("feeds_file", 1, true))
	end)

	it("removes the line of a channel, and keeps the rest of the file", function()
		local path = feeds_file('return {\n\t-- keep me\n\t{ url = "UCone", name = "One" },\n\t"UCtwo",\n}\n')
		h.ok(feeds.remove_channel("UCone"))
		h.eq('return {\n\t-- keep me\n\t"UCtwo",\n}', read(path))
		h.ok(feeds.remove_channel("UCtwo"))
		h.eq({}, feeds.channels({}))
	end)

	it("leaves an entry that shares its line with more to be removed by hand", function()
		local path = feeds_file('return { "UCone", "UCtwo" }\n')
		local ok, err = feeds.remove_channel("UCone")
		h.eq(nil, ok)
		h.ok(err:find("by hand", 1, true), err)
		h.eq('return { "UCone", "UCtwo" }', read(path))
	end)
end)

describe("a fetch asked for while one runs", function()
	it("is made once that one has ended, so a channel added meanwhile is fetched too", function()
		h.setup({ feeds = { "UCone" } })
		local calls = 0
		feeds.fetch(function()
			calls = calls + 1
		end)
		config.options.feeds = { "UCone", "UCtwo" }
		feeds.fetch(function() end)
		h.wait(function()
			return calls == 2 and not feeds.state.fetching
		end, "the second fetch")
		h.eq(2, #h.read_lines(vim.env.YT_STUB_CURL_LOG) - 1, "the second fetch reads both channels")
	end)
end)
