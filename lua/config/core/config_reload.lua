local M = {}

-- lazy.nvim parses an edited spec again but runs no config, so a saved file under lua/plugins/
-- runs the config of its loaded plugins here, as lazy.nvim does at startup.
local function reload_plugin_spec(file)
	local ok, spec = pcall(dofile, file)
	if not ok then
		vim.notify(spec, vim.log.levels.ERROR)
		return
	end

	local specs = type(spec[1]) == "table" and spec or { spec }
	require("lazy.core.plugin").load()

	local plugins = require("lazy.core.config").plugins

	for _, s in ipairs(specs) do
		local name = s.name or vim.fs.basename(s.dir or s[1]):gsub("%.git$", "")
		local plugin = plugins[name]
		local configured = plugin and (plugin.config or plugin.opts)
		if configured and plugin._.loaded then
			require("lazy.core.loader").config(plugin)
		end
	end
end

local function reload_ftplugin(file)
	local filetype = vim.fn.fnamemodify(file, ":t:r")

	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.bo[buf].filetype == filetype then
			vim.api.nvim_buf_call(buf, function()
				vim.cmd.source(file)
			end)
		end
	end
end

-- Neovim caches each parsed query, and query.get:clear() is the call query.set makes to drop it.
local function reload_queries()
	vim.treesitter.query.get:clear()

	for buf in pairs(vim.treesitter.highlighter.active) do
		vim.treesitter.stop(buf)
		vim.treesitter.start(buf)
	end
end

function M.reload(file)
	-- The config directory can be a symlink or junction, and Windows paths use backslashes.
	local config_dir = vim.fs.normalize(vim.fn.resolve(vim.fn.stdpath("config"))) .. "/"
	file = vim.fs.normalize(vim.fn.resolve(file))
	if not vim.startswith(file, config_dir) then
		return
	end

	local relative = file:sub(#config_dir + 1)
	if vim.startswith(relative, "plugins/") then
		return
	end

	if relative == "init.lua" or relative == "lua/config/lazy.lua" then
		vim.notify(relative .. " is not reloaded: lazy.nvim sets up only once, restart Neovim")
		return
	end

	if vim.startswith(relative, "lua/plugins/") then
		reload_plugin_spec(file)
	elseif relative:match("^lua/.+%.lua$") then
		local module = relative:gsub("^lua/", ""):gsub("%.lua$", ""):gsub("/", ".")
		package.loaded[module] = nil
		require(module)
	elseif relative:match("^after/ftplugin/.+%.lua$") then
		reload_ftplugin(file)
	elseif relative:match("^after/queries/") then
		reload_queries()
	end
end

return M
