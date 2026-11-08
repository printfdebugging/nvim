-- A completion source for help files: after a bar, it offers the files in the assets directory
-- beside the file, so |shot.png| can be typed as a link to an image there. The name is inserted
-- with the closing bar, unless one already follows.

local source = {}

function source.new()
	return setmetatable({}, { __index = source })
end

function source:is_available()
	return vim.bo.filetype == "help"
end

function source:get_keyword_pattern()
	return [[[[:alnum:]_.-]*]]
end

function source:complete(params, callback)
	if not params.context.cursor_before_line:match("|[%w_.-]*$") then
		return callback({})
	end

	local dir = vim.fs.joinpath(vim.fs.dirname(vim.api.nvim_buf_get_name(params.context.bufnr)), "assets")
	local closed = params.context.cursor_after_line:sub(1, 1) == "|"
	local items = {}
	for name, kind in vim.fs.dir(dir) do
		if kind == "file" then
			table.insert(items, {
				label = name,
				insertText = closed and name or name .. "|",
				kind = require("cmp").lsp.CompletionItemKind.File,
			})
		end
	end

	callback(items)
end

return source
