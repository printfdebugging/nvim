-- The attributes of an image, written the same way in the link of a help file and in a gallery
-- file: the name of the image, then words and key=value fields with spaces between them:
--
--    |court.png cellw=26 left link=https://example.org/court/ alt="The court at dusk"|
--    [court.png link=https://example.org/court/ alt="The court at dusk"]
--
-- A name or a value with spaces in it stands in double quotes, where \" is a quote and \\ a
-- backslash. A quoted text ends on the line it starts on. A link in a help file cannot hold a
-- vertical bar, which is %7C in an address.

local M = {}

-- What an image can carry beside its size: the address a click on it opens on the published page,
-- the text that stands for it, and the text under it in the viewer.
M.keys = { "link", "alt", "caption" }

-- Reads the word or field that starts at a byte of text. Inside brackets a closing bracket ends a
-- bare word. Returns { key, value, raw, unclosed } and the byte after it. A name is not split at
-- its = sign.
function M.token(text, at, bracketed, is_name)
	local start = at
	local key = not is_name and text:match("^([%a_][%w_]*)=", at) or nil
	if key then
		at = at + #key + 1
	end

	if text:sub(at, at) ~= '"' then
		local value = text:match(bracketed and "^[^%s%]]*" or "^%S*", at)
		at = at + #value
		return { key = key, value = value, raw = text:sub(start, at - 1) }, at
	end

	local value = {}
	at = at + 1
	while true do
		local char = text:sub(at, at)
		if char == "" or char == "\n" then
			return { key = key, value = table.concat(value), raw = text:sub(start, at - 1), unclosed = true }, at
		elseif char == '"' then
			return { key = key, value = table.concat(value), raw = text:sub(start, at) }, at + 1
		elseif char == "\\" and text:match('^["\\]', at + 1) then
			at = at + 1
			char = text:sub(at, at)
		end
		table.insert(value, char)
		at = at + 1
	end
end

-- The parts of the text between the bars of a link: { name, fields, words, tokens }, with the
-- fields by key, the words that are no fields, and every token after the name. The name is nil for
-- a text that is empty or starts with a space.
function M.parse(inner)
	local link = { fields = {}, words = {}, tokens = {} }
	if not inner:match("^%S") then
		return link
	end

	local name, at = M.token(inner, 1, false, true)
	link.name = name.value
	at = inner:find("%S", at)
	while at do
		local token
		token, at = M.token(inner, at)
		table.insert(link.tokens, token)
		if token.key then
			link.fields[token.key] = token.value
		else
			table.insert(link.words, token.value)
		end
		at = inner:find("%S", at)
	end
	return link
end

-- The whole number a value starts with, or nil.
function M.number(value)
	return tonumber(value and value:match("^%d+"))
end

-- A name or a value as it is written, in quotes when it needs them.
function M.quote(value)
	if value ~= "" and not value:find('[%s"%[%]]') then
		return value
	end
	return '"' .. value:gsub('[\\"]', "\\%0") .. '"'
end

-- An image as it is written in a gallery file: its name, in brackets with its attributes if it has
-- any of M.keys.
function M.entry(name, fields)
	local words = { M.quote(name) }
	for _, key in ipairs(M.keys) do
		if fields[key] then
			table.insert(words, key .. "=" .. M.quote(fields[key]))
		end
	end
	if #words == 1 then
		return words[1]
	end
	return "[" .. table.concat(words, " ") .. "]"
end

return M
