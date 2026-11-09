-- A completion source for help files: after a bar, it offers the tags from the nearest tags file
-- in the directory of the file or above it, which is where :helptags writes them.

local source = {}

function source.new()
	return setmetatable({}, { __index = source })
end

function source:is_available()
	return vim.bo.filetype == "help"
end

function source:get_keyword_pattern()
	return [=[[^|[:space:]]*]=]
end

function source:complete(params, callback)
	if not params.context.cursor_before_line:match("|[^|%s]*$") then
		return callback({})
	end

	local tags = vim.fs.find("tags", {
		upward = true,
		path = vim.fs.dirname(vim.api.nvim_buf_get_name(params.context.bufnr)),
		type = "file",
	})[1]
	if not tags then
		return callback({})
	end

	local closed = params.context.cursor_after_line:sub(1, 1) == "|"
	local items = {}
	for _, line in ipairs(vim.fn.readfile(tags)) do
		local tag, file = line:match("^([^\t]+)\t([^\t]+)")
		if tag and file ~= "tags" and not tag:match("^!_TAG_") then
			table.insert(items, {
				label = tag,
				insertText = closed and tag or tag .. "|",
				menu = file,
				kind = require("cmp").lsp.CompletionItemKind.Reference,
			})
		end
	end

	callback(items)
end

return source
