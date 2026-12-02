-- Writing a file whole.

local M = {}

-- Writes the text beside the file and moves it over the file, so a reader never finds half of it.
-- Returns true, or nothing and the reason.
function M.write(path, text)
	vim.fn.mkdir(vim.fs.dirname(path), "p")
	local partial = path .. ".part"
	local file, err = io.open(partial, "w")
	if not file then
		return nil, err
	end
	file:write(text)
	file:close()
	local ok, rename_err = vim.uv.fs_rename(partial, path)
	if not ok then
		return nil, rename_err
	end
	return true
end

return M
