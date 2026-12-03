local h = require("helpers")
local config = require("yt.config")

describe("the key options", function()
	it("keep every default key that is not given", function()
		h.setup({ keys = { results = { download = "X" } } })
		h.eq("X", config.options.keys.results.download)
		h.eq("<CR>", config.options.keys.results.play)
		h.eq("s", config.options.keys.lists.search)
	end)

	it("replace a default list whole", function()
		h.setup({ keys = { downloads = { remove = { "y" } } } })
		h.eq({ "y" }, config.options.keys.downloads.remove)
	end)

	it("turn an action off with false", function()
		h.setup({ keys = { library = { delete = false } } })
		h.eq(false, config.options.keys.library.delete)
		h.eq({}, config.key_list(config.options.keys.library.delete))
	end)

	it("warn about a name that does not exist", function()
		h.setup({ keys = { results = { downlaod = "X" }, resluts = {} } })
		table.sort(h.notes)
		h.eq({
			"yt.nvim: there is no action downlaod in keys.results",
			"yt.nvim: there is no pane called resluts in keys",
		}, h.notes)
	end)
end)

describe("options", function()
	it("warn about a name that does not exist", function()
		h.setup({ cache_dir = "/tmp/x" })
		h.eq({ "yt.nvim: there is no option called cache_dir" }, h.notes)
	end)
end)

describe("argument lists", function()
	it("given replace the default list whole", function()
		h.setup({ audio_args = { "-x" } })
		h.eq({ "-x" }, config.options.audio_args)
		h.setup()
		h.eq({ "-f", "bestaudio", "-x", "--audio-format", "opus", "--embed-metadata" }, config.options.audio_args)
	end)
end)

describe("paths", function()
	it("may start with a tilde", function()
		h.setup({ download_dir = "~/Videos/Youtube" })
		h.eq(vim.fs.joinpath(vim.env.HOME, "Videos", "Youtube"), config.options.download_dir)
	end)

	it("are made absolute, so they do not follow the current directory", function()
		h.setup({ download_dir = "videos" })
		h.eq(vim.fs.joinpath(vim.fn.getcwd(), "videos"), config.options.download_dir)
	end)
end)
