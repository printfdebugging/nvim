-- Drawing a thumbnail in a window, through the image support of snacks.nvim. Without snacks.nvim, or
-- in a terminal without the kitty graphics protocol, nothing is drawn.

local M = {}

local placements = {} -- buffer -> the placement drawn last
local replaced = {} -- buffer -> the placements still on screen until the last one is drawn

local function snacks()
	local ok, module = pcall(require, "snacks")
	if ok and type(module) == "table" and module.image then
		return module
	end
end

function M.available()
	local module = snacks()
	if not module then
		return false
	end
	local ok, supported = pcall(module.image.supports_terminal)
	return ok and supported == true
end

-- Hands a picture to snacks.nvim before it is shown. snacks reads its size with ImageMagick and sends
-- it to the terminal once, so showing it later takes no time.
function M.preload(file)
	local module = snacks()
	if module and M.available() then
		pcall(module.image.image.new, file)
	end
end

local function close_replaced(buf)
	for _, placement in ipairs(replaced[buf] or {}) do
		pcall(placement.close, placement)
	end
	replaced[buf] = nil
end

function M.clear(buf)
	close_replaced(buf)
	local placement = placements[buf]
	placements[buf] = nil
	if placement then
		pcall(placement.close, placement)
	end
end

-- Returns the cells a picture of the given pixel size takes when it is made as large as the box
-- allows. The terminal tells the pixel size of a cell.
function M.fit(pixels, cell, box)
	local aspect = (pixels.width / cell.width) / (pixels.height / cell.height)
	local width, height = box.width, math.floor(box.width / aspect + 0.5)
	if height > box.height then
		height = box.height
		width = math.floor(box.height * aspect + 0.5)
	end
	return { width = math.max(1, math.min(width, box.width)), height = math.max(1, math.min(height, box.height)) }
end

-- Draws a picture as large as the window allows, in its middle. The buffer holds one empty line for
-- each row of the window, so the picture can stand on any of them. The picture drawn before stays
-- until the new one is on screen, so the window is never blank in between.
function M.show(buf, win, file)
	local module = snacks()
	if not module or not M.available() then
		M.clear(buf)
		return false
	end
	local box = { width = vim.api.nvim_win_get_width(win), height = vim.api.nvim_win_get_height(win) }
	local pixels = module.image.util.dim(file)
	local terminal = module.image.terminal.size()
	local size = M.fit(pixels, { width = terminal.cell_width, height = terminal.cell_height }, box)

	if vim.api.nvim_buf_line_count(buf) ~= box.height then
		local lines = {}
		for index = 1, box.height do
			lines[index] = ""
		end
		vim.bo[buf].modifiable = true
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		vim.bo[buf].modifiable = false
	end

	local row = math.floor((box.height - size.height) / 2) + 1
	local col = math.floor((box.width - size.width) / 2)
	if placements[buf] then
		replaced[buf] = replaced[buf] or {}
		table.insert(replaced[buf], placements[buf])
	end
	-- The picture covers a range of the empty lines, one row on each, and hides them. Without the
	-- range, its rows would be added as extra lines under the first one. An inline placement shows
	-- nothing while the picture loads. Once it is drawn, the pictures it replaces go.
	local placement
	placement = module.image.placement.new(buf, file, {
		pos = { row, col },
		range = { row, col, row + size.height - 1, col },
		conceal = true,
		inline = true,
		width = size.width,
		height = size.height,
		on_update = function()
			if placements[buf] == placement then
				close_replaced(buf)
			end
		end,
	})
	placements[buf] = placement
	return true
end

return M
