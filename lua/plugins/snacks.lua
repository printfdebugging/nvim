local snacks_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "snacks.nvim")

-- Only the image module of snacks is turned on. It draws images with the kitty graphics protocol,
-- so they show in kitty, Ghostty, WezTerm and the st build carrying the kitty graphics patch.
return {
	dir = snacks_dir,
	cond = vim.env.WT_SESSION == nil,
	priority = 1000,
	lazy = false,
	opts = {
		image = {
			enabled = true,
			-- Without this, an SVG is drawn on white.
			convert = { magick = { svg = { "-background", "none", "-density", 192, "{src}[{page}]" } } },
			doc = {
				enabled = false,
				inline = true,
				float = false,
				max_width = 80,
				max_height = 30,
			},
		},
	},
	config = function(_, opts)
		-- The st build carrying the kitty graphics patch answers the version query with st-graphics,
		-- and under tmux the terminal is known only by its TERM, such as st-256color.
		table.insert(require("snacks.image.terminal").envs(), {
			name = "st",
			terminal = "^st%-",
			supported = true,
			placeholders = true,
		})
		-- An image is opened by an autocommand whose pattern is case-sensitive, so photo.JPG needs
		-- an uppercase format of its own.
		local formats = require("snacks").config.get("image", { formats = {} }).formats
		opts.image.formats = vim.list_extend(vim.deepcopy(formats), vim.tbl_map(string.upper, formats))
		require("snacks").setup(opts)
		require("config.core.helpimages").setup()
	end,
}
