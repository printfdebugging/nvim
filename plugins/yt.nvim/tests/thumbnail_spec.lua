local h = require("helpers")
local thumbnail = require("yt.thumbnail")

local function describe_picture(path)
	local result = vim.system({ "magick", "identify", "-format", "%w %h %[colorspace]", path }, { text = true }):wait()
	return result.stdout
end

local function top_left_pixel(path)
	local result = vim.system({ "magick", path, "-format", "%[fx:int(255*p{0,0}.r)]", "info:" }, { text = true }):wait()
	return tonumber(result.stdout)
end

describe("thumbnails", function()
	before_each(function()
		h.setup()
	end)

	it("are kept as grey 1280x720 pictures with the bars cropped off", function()
		local path = h.await(function(done)
			thumbnail.get("aaaaaaaaaa1", done)
		end)
		h.eq(vim.fs.joinpath(require("yt.config").options.thumbnail_dir, "aaaaaaaaaa1.1280.grey.png"), path)
		h.eq("1280 720 Gray", describe_picture(path))
		h.ok(top_left_pixel(path) > 40, "the black bar above the picture is cropped off")
	end)

	it("keep their colours when grey thumbnails are turned off, even after a grey one was fetched", function()
		h.await(function(done)
			thumbnail.get("aaaaaaaaaa1", done)
		end)
		require("yt.config").options.grey_thumbnails = false
		local path = h.await(function(done)
			thumbnail.get("aaaaaaaaaa1", done)
		end)
		h.eq("1280 720 sRGB", describe_picture(path))
	end)

	it("are asked for in two sizes at once, and come from the medium one when the largest is missing", function()
		vim.env.YT_STUB_MISSING = "maxresdefault"
		local path = h.await(function(done)
			thumbnail.get("aaaaaaaaaa1", done)
		end)
		h.ok(path)
		h.eq({
			"https://i.ytimg.com/vi/aaaaaaaaaa1/maxresdefault.jpg",
			"https://i.ytimg.com/vi/aaaaaaaaaa1/hqdefault.jpg",
		}, h.read_lines(vim.env.YT_STUB_CURL_LOG))
		h.eq(1, #h.read_lines(vim.env.YT_STUB_CURL_RUNS), "one curl for both sizes")
	end)

	it("are missing when no size is there, and leave no files behind", function()
		vim.env.YT_STUB_MISSING = "."
		local path = h.await(function(done)
			thumbnail.get("aaaaaaaaaa1", done)
		end)
		h.eq(nil, path)
		h.eq({}, vim.fn.readdir(require("yt.config").options.thumbnail_dir))
	end)

	it("of videos asked for together are fetched by one curl, and the first by one of its own", function()
		local ids = { "aaaaaaaaaa1", "bbbbbbbbbb2", "ccccccccccc", "ddddddddddd" }
		local ready = 0
		for _, id in ipairs(ids) do
			thumbnail.get(id, function(path)
				ready = ready + (path and 1 or 0)
			end)
		end
		h.wait(function()
			return ready == #ids
		end, "every thumbnail")
		h.eq(2, #h.read_lines(vim.env.YT_STUB_CURL_RUNS), "one for the first video, one for the rest")
		h.eq(8, #h.read_lines(vim.env.YT_STUB_CURL_LOG), "two sizes of each")
		for _, name in ipairs(vim.fn.readdir(require("yt.config").options.thumbnail_dir)) do
			h.ok(name:match("%.png$") and not name:match("^%."), "only the finished thumbnails stay: " .. name)
		end
	end)

	it("are fetched once when asked for twice at the same time, and not again later", function()
		local first, second
		thumbnail.get("aaaaaaaaaa1", function(path)
			first = path
		end)
		thumbnail.get("aaaaaaaaaa1", function(path)
			second = path
		end)
		h.wait(function()
			return first and second
		end, "both callbacks")
		h.eq(first, second)
		local again = h.await(function(done)
			thumbnail.get("aaaaaaaaaa1", done)
		end)
		h.eq(first, again)
		h.eq(1, #h.read_lines(vim.env.YT_STUB_CURL_RUNS))
	end)
end)
