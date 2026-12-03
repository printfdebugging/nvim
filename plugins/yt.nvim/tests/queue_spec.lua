local h = require("helpers")
local config = require("yt.config")
local library = require("yt.library")
local queue = require("yt.queue")

local function result(id, title)
	return { id = id, title = title or ("Video " .. id), channel = "A channel", duration = 60 }
end

local function saved_queue()
	local file = io.open(queue.file(), "r")
	if not file then
		return nil
	end
	local payload = vim.json.decode(file:read("*a"))
	file:close()
	return payload.items
end

local function process_ended(pid)
	return vim.uv.kill(pid, 0) ~= 0
end

describe("the download queue", function()
	before_each(function()
		h.setup()
	end)

	it("downloads a video into the folder of today, and then lets it go", function()
		h.ok(queue.add(result("aaaaaaaaaa1", "Git rebase explained")))
		h.eq("downloading", queue.items[1].state)
		h.wait(function()
			return #queue.items == 0
		end, "the download to finish")

		local path = vim.fs.joinpath(library.target_dir(os.time()), "Stub title [aaaaaaaaaa1].mp4")
		h.ok(h.exists(path), path)
		h.eq({}, saved_queue())
		h.eq(false, h.exists(queue.log_path("aaaaaaaaaa1")), "the log goes with the download")
		h.eq({ "Saved Git rebase explained" }, h.notes)
	end)

	it("is saved as soon as a video is added", function()
		vim.env.YT_STUB_DELAY = "1"
		queue.add(result("aaaaaaaaaa1"))
		local items = saved_queue()
		h.eq(1, #items)
		h.eq("aaaaaaaaaa1", items[1].id)
		h.eq("downloading", items[1].state)
		h.ok(items[1].pid)
		queue.remove("aaaaaaaaaa1")
	end)

	it("reports how far a download has got", function()
		vim.env.YT_STUB_DELAY = "0.4"
		queue.add(result("aaaaaaaaaa1"))
		h.wait(function()
			queue.tick()
			return (queue.items[1].percent or 0) > 0
		end, "a percentage")
		h.ok(queue.items[1].detail:find("of 12.00MiB", 1, true), queue.items[1].detail)
	end)

	it("runs as many downloads at a time as the options say", function()
		vim.env.YT_STUB_DELAY = "0.3"
		queue.add(result("aaaaaaaaaa1"))
		queue.add(result("bbbbbbbbbb2"))
		h.eq({ "downloading", "waiting" }, { queue.items[1].state, queue.items[2].state })
		h.wait(function()
			return #queue.items == 1 and queue.items[1].state == "downloading"
		end, "the second download to start")
		h.wait(function()
			return #queue.items == 0
		end, "both downloads")

		h.setup({ parallel_downloads = 2 })
		vim.env.YT_STUB_DELAY = "0.3"
		queue.add(result("ccccccccccc"))
		queue.add(result("ddddddddddd"))
		h.eq({ "downloading", "downloading" }, { queue.items[1].state, queue.items[2].state })
		h.wait(function()
			return #queue.items == 0
		end, "both downloads")
	end)

	it("keeps a failed download with the reason, and tries it again when asked", function()
		vim.env.YT_STUB_FAIL = "Video unavailable"
		queue.add(result("aaaaaaaaaa1"))
		h.wait(function()
			return queue.items[1].state == "failed"
		end, "the failure")
		h.eq("ERROR: [youtube] Video unavailable", queue.items[1].error)
		h.eq("failed", saved_queue()[1].state)

		vim.env.YT_STUB_FAIL = nil
		queue.retry("aaaaaaaaaa1")
		h.wait(function()
			return #queue.items == 0
		end, "the second try")
	end)

	it("does not add a video twice, or one already downloaded", function()
		vim.env.YT_STUB_DELAY = "1"
		h.eq(true, queue.add(result("aaaaaaaaaa1")))
		h.eq({ false, "already in the queue" }, { queue.add(result("aaaaaaaaaa1")) })
		queue.remove("aaaaaaaaaa1")

		h.touch(vim.fs.joinpath(config.options.download_dir, "Old [bbbbbbbbbb2].mp4"))
		h.eq({ false, "already downloaded" }, { queue.add(result("bbbbbbbbbb2")) })
		h.eq(0, #queue.items)
	end)

	it("stops a download that is taken out, and removes what it wrote", function()
		vim.env.YT_STUB_DELAY = "5"
		queue.add(result("aaaaaaaaaa1"))
		local item = queue.items[1]
		local partial = h.touch(vim.fs.joinpath(item.dir, "Stub title [aaaaaaaaaa1].mp4.part"))
		h.wait(function()
			return h.exists(queue.log_path("aaaaaaaaaa1"))
		end, "the download to start")
		queue.remove("aaaaaaaaaa1")
		h.eq(0, #queue.items)
		h.wait(function()
			return process_ended(item.pid)
		end, "the process to end")
		h.wait(function()
			return not h.exists(partial)
		end, "the partial file to go")
	end)

	it("keeps the files of a video added again right after it was taken out", function()
		vim.env.YT_STUB_DELAY = "1"
		queue.add(result("aaaaaaaaaa1"))
		local dir = queue.items[1].dir
		queue.remove("aaaaaaaaaa1")
		queue.add(result("aaaaaaaaaa1"))
		local partial = h.touch(vim.fs.joinpath(dir, "Stub title [aaaaaaaaaa1].mp4.part"))
		vim.wait(800)
		h.ok(h.exists(partial), "the cleanup of the first download leaves the second one's file")
		queue.remove("aaaaaaaaaa1")
	end)

	it("quotes the download command for sh whatever 'shell' is", function()
		local shell = vim.o.shell
		vim.o.shell = "fish"
		h.eq([['a\b c']], queue._quote([[a\b c]]))
		h.eq([['it'\''s']], queue._quote("it's"))
		vim.o.shell = shell
		local echoed = vim.system({ "sh", "-c", "printf %s " .. queue._quote([[a\b 'q' !x]]) }, { text = true }):wait()
		h.eq([[a\b 'q' !x]], echoed.stdout)
	end)

	it("downloads the audio of a video into the audio folder, beside its video", function()
		h.ok(queue.add(result("aaaaaaaaaa1", "Song"), "audio"))
		h.ok(queue.add(result("aaaaaaaaaa1", "Song")))
		h.eq({ "audio", "video" }, { queue.items[1].kind, queue.items[2].kind })
		h.eq({ false, "already in the queue" }, { queue.add(result("aaaaaaaaaa1"), "audio") })
		h.wait(function()
			return #queue.items == 0
		end, "both downloads")
		h.ok(h.exists(vim.fs.joinpath(library.target_dir(os.time(), "audio"), "Stub title [aaaaaaaaaa1].opus")))
		h.ok(h.exists(vim.fs.joinpath(library.target_dir(os.time()), "Stub title [aaaaaaaaaa1].mp4")))
		h.eq({ "Saved the audio of Song", "Saved Song" }, h.notes)
		h.eq({ false, "already downloaded" }, { queue.add(result("aaaaaaaaaa1"), "audio") })
	end)

	it("counts a download that ended with an error as failed, even when it left a file", function()
		vim.env.YT_STUB_EXIT = "1"
		queue.add(result("aaaaaaaaaa1"), "audio")
		h.wait(function()
			return queue.items[1].state == "failed"
		end, "the failure")
		h.eq("yt-dlp stopped with code 1", queue.items[1].error)
		h.eq({}, h.notes, "nothing is reported as saved")
	end)

	it("takes out the audio of a video and leaves its video", function()
		vim.env.YT_STUB_DELAY = "1"
		queue.add(result("aaaaaaaaaa1"))
		queue.add(result("aaaaaaaaaa1"), "audio")
		queue.remove("aaaaaaaaaa1", "audio")
		h.eq(1, #queue.items)
		h.eq("video", queue.items[1].kind)
		queue.remove("aaaaaaaaaa1")
	end)

	it("downloads a video added again right after it was taken out", function()
		vim.env.YT_STUB_DELAY = "0.3"
		queue.add(result("aaaaaaaaaa1"))
		queue.remove("aaaaaaaaaa1")
		queue.add(result("aaaaaaaaaa1"))
		h.wait(function()
			return #queue.items == 0 or queue.items[1].state ~= "downloading"
		end, "the second download")
		h.eq(0, #queue.items, "the end of the first process does not count for the second")
	end)
end)

describe("after a restart, the queue", function()
	before_each(function()
		h.setup()
	end)

	it("keeps reading the progress of the next download after one ended while Neovim was closed", function()
		vim.env.YT_STUB_DELAY = "0.5"
		queue.add(result("aaaaaaaaaa1"))
		queue.add(result("bbbbbbbbbb2"))
		queue._reset()
		queue.load()
		h.wait(function()
			local item = queue.items[1]
			return item and item.id == "bbbbbbbbbb2" and (item.percent or 0) > 0
		end, "the progress of the second download", 8000)
		h.wait(function()
			return #queue.items == 0
		end, "both downloads")
	end)

	it("follows a download that kept running while Neovim was closed", function()
		vim.env.YT_STUB_DELAY = "0.5"
		queue.add(result("aaaaaaaaaa1"))
		-- Forget the process, the way a new Neovim knows nothing of it.
		queue._reset()
		queue.load()
		h.eq("downloading", queue.items[1].state)
		h.wait(function()
			return #queue.items == 0
		end, "the download to be noticed as finished", 8000)
		h.eq({ "Saved Video aaaaaaaaaa1" }, h.notes)
	end)

	it("marks a download whose process is gone and left no video as failed", function()
		vim.fn.mkdir(config.options.state_dir, "p")
		local file = assert(io.open(queue.file(), "w"))
		file:write(vim.json.encode({ items = { { id = "aaaaaaaaaa1", title = "Lost", state = "downloading", pid = 999999999 } } }))
		file:close()
		queue.load()
		h.eq("failed", queue.items[1].state)
		h.eq("the download stopped while Neovim was closed, and left no video", queue.items[1].error)
	end)

	it("reads a download saved without a kind as a video", function()
		vim.fn.mkdir(config.options.state_dir, "p")
		local file = assert(io.open(queue.file(), "w"))
		file:write(vim.json.encode({ items = { { id = "aaaaaaaaaa1", title = "Old", state = "failed", error = "x" } } }))
		file:close()
		queue.load()
		h.eq("video", queue.items[1].kind)
		h.ok(queue.find("aaaaaaaaaa1"))
	end)

	it("starts the downloads that were waiting", function()
		vim.fn.mkdir(config.options.state_dir, "p")
		local file = assert(io.open(queue.file(), "w"))
		file:write(vim.json.encode({ items = { { id = "aaaaaaaaaa1", title = "Waiting", state = "waiting" } } }))
		file:close()
		queue.load()
		h.wait(function()
			return #queue.items == 0
		end, "the download")
	end)
end)
