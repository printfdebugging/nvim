local h = require("helpers")
local ytdlp = require("yt.ytdlp")

describe("search", function()
	before_each(function()
		h.setup()
	end)

	it("returns the videos with their title, channel and length", function()
		local results, err = h.await(function(done)
			ytdlp.search("git rebase", done)
		end)
		h.eq(nil, err)
		h.eq(3, #results, "a result without an id is left out")
		h.eq({
			id = "aaaaaaaaaa1",
			title = "Git rebase explained",
			channel = "A channel",
			channel_id = "UCachannel",
			duration = 754,
			url = "https://www.youtube.com/watch?v=aaaaaaaaaa1",
		}, results[1])
		h.eq("An uploader", results[2].channel, "the uploader stands in for a missing channel")
		h.eq(nil, results[2].duration)
		h.eq(true, results[3].live)
	end)

	it("leaves out an entry whose id is not plain letters, digits, - and _", function()
		h.eq(nil, ytdlp.result({ id = "../../etc/x", title = "Bad" }))
		h.eq(nil, ytdlp.result({ id = "a b", title = "Bad" }))
		h.eq("-abc_DEF123", ytdlp.result({ id = "-abc_DEF123", title = "Good" }).id)
	end)

	it("tells yt-dlp to ignore its configuration file", function()
		for _, attempt in ipairs(ytdlp.attempts({ "x" })) do
			h.eq("--ignore-config", attempt[2])
		end
	end)

	it("asks for as many results as the options say", function()
		h.await(function(done)
			ytdlp.search("git rebase", done)
		end)
		local calls = h.read_lines(vim.env.YT_STUB_CALLS)
		h.eq(1, #calls)
		h.ok(calls[1]:find("ytsearch5:git rebase", 1, true), calls[1])
	end)

	it("asks for a later page by its places in the search", function()
		local results = h.await(function(done)
			ytdlp.search("git rebase", done, 26)
		end)
		local calls = h.read_lines(vim.env.YT_STUB_CALLS)
		h.ok(calls[1]:find("--playlist-items 26-30", 1, true), calls[1])
		h.ok(calls[1]:find("ytsearch30:git rebase", 1, true), calls[1])
		h.eq("more0000027", results[2].id)
		h.eq(5, #results)
	end)

	it("gives the error yt-dlp printed when it fails", function()
		vim.env.YT_STUB_FAIL = "Sign in to confirm you are not a bot"
		local results, err = h.await(function(done)
			ytdlp.search("git rebase", done)
		end)
		h.eq(nil, results)
		h.eq("ERROR: [youtube] Sign in to confirm you are not a bot", err)
	end)

	it("says so when yt-dlp is not installed", function()
		require("yt.config").options.commands.yt_dlp = "/nonexistent/yt-dlp"
		local results, err = h.await(function(done)
			ytdlp.search("git rebase", done)
		end)
		h.eq(nil, results)
		h.ok(err:find("could not run /nonexistent/yt%-dlp"), err)
	end)
end)

describe("cookies", function()
	it("are sent when the file exists", function()
		local dir = h.setup()
		local cookies = h.touch(vim.fs.joinpath(dir, "cookies.txt"))
		require("yt.config").options.cookies = cookies
		h.await(function(done)
			ytdlp.search("git rebase", done)
		end)
		local calls = h.read_lines(vim.env.YT_STUB_CALLS)
		h.eq(1, #calls)
		h.ok(calls[1]:find("--cookies " .. cookies, 1, true), calls[1])
	end)

	it("that are refused are left out on a second try", function()
		local dir = h.setup()
		require("yt.config").options.cookies = h.touch(vim.fs.joinpath(dir, "cookies.txt"))
		vim.env.YT_STUB_REJECT_COOKIES = "1"
		local results, err = h.await(function(done)
			ytdlp.search("git rebase", done)
		end)
		h.eq(nil, err)
		h.eq(3, #results)
		local calls = h.read_lines(vim.env.YT_STUB_CALLS)
		h.eq(2, #calls)
		h.eq(nil, calls[2]:find("--cookies", 1, true))
	end)

	it("are not sent when the file is missing", function()
		local dir = h.setup()
		require("yt.config").options.cookies = vim.fs.joinpath(dir, "missing.txt")
		h.eq(1, #ytdlp.attempts({ "x" }))
	end)
end)
