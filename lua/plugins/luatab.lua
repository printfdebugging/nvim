local luatab_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "luatab.nvim")
local nvim_web_devicons_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-web-devicons")

return {
	dir = luatab_dir,
	requires = { dir = nvim_web_devicons_dir },
	config = function()
		local luatab = require("luatab")

		-- The default tabline ends in a close button.
		luatab.setup({
			tabline = function()
				local line = ""
				for i = 1, vim.fn.tabpagenr("$") do
					line = line .. luatab.helpers.cell(i)
				end

				return line .. "%#TabLineFill#"
			end,
		})
	end,
}
