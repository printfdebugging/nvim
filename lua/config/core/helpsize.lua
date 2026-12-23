-- Reads the size of an image from the header of its file, without running ImageMagick.

local M = {}

local function u32(data, at)
	local a, b, c, d = data:byte(at, at + 3)
	return ((a * 256 + b) * 256 + c) * 256 + d
end

-- The number in count bytes of data from at, the lowest byte first.
local function le(data, at, count)
	local value = 0
	for index = at + count - 1, at, -1 do
		value = value * 256 + data:byte(index)
	end
	return value
end

-- The width and height of a WebP image, from the header of its lossy, lossless or extended format.
local function webp_size(data)
	local format = data:sub(13, 16)
	if format == "VP8 " and #data >= 30 then
		return le(data, 27, 2) % 16384, le(data, 29, 2) % 16384
	elseif format == "VP8L" and #data >= 25 then
		local bits = le(data, 22, 4)
		return bits % 16384 + 1, math.floor(bits / 16384) % 16384 + 1
	elseif format == "VP8X" and #data >= 30 then
		return le(data, 25, 3) + 1, le(data, 28, 3) + 1
	end
end

-- The width and height of an image in pixels, or nothing for a format that is not read here, such as
-- AVIF.
function M.read(path)
	local file = io.open(path, "rb")
	local data = file and file:read(1024 * 1024)
	if file then
		file:close()
	end
	if not data or #data < 24 then
		return nil
	end

	if data:sub(1, 4) == "RIFF" and data:sub(9, 12) == "WEBP" then
		return webp_size(data)
	end

	if data:sub(1, 2) == "BM" and #data >= 26 then
		local height = le(data, 23, 4)
		return le(data, 19, 4), height >= 2 ^ 31 and 2 ^ 32 - height or height
	end

	if data:sub(1, 8) == "\137PNG\r\n\26\n" then
		return u32(data, 17), u32(data, 21)
	end

	if data:sub(1, 3) == "GIF" then
		local a, b, c, d = data:byte(7, 10)
		return a + b * 256, c + d * 256
	end

	if data:sub(1, 2) == "\255\216" then
		local at = 3
		while at + 8 <= #data and data:byte(at) == 255 do
			local marker = data:byte(at + 1)
			local length = data:byte(at + 2) * 256 + data:byte(at + 3)
			local frame = marker >= 0xC0 and marker <= 0xCF and marker ~= 0xC4 and marker ~= 0xC8 and marker ~= 0xCC
			if frame then
				return data:byte(at + 7) * 256 + data:byte(at + 8), data:byte(at + 5) * 256 + data:byte(at + 6)
			end
			at = at + 2 + length
		end
		return nil
	end

	-- A size in another unit, such as 100%, says nothing in pixels, and the view box is used.
	local width = data:match('<svg[^>]-%swidth="([%d.]+)"') or data:match('<svg[^>]-%swidth="([%d.]+)px"')
	local height = data:match('<svg[^>]-%sheight="([%d.]+)"') or data:match('<svg[^>]-%sheight="([%d.]+)px"')
	if width and height then
		return tonumber(width), tonumber(height)
	end

	local box_width, box_height = data:match('viewBox="%s*[%d.%-]+[%s,]+[%d.%-]+[%s,]+([%d.]+)[%s,]+([%d.]+)')
	if box_width and box_height then
		return tonumber(box_width), tonumber(box_height)
	end

	return nil
end

return M
