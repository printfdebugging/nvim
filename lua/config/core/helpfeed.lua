-- Writes the Atom feed of a published site: an item for each new note, each new dated entry, and
-- each day a note changed, with the sections that changed. The items are kept in feed-state.lua at
-- the root of the site, so a rebuilt build folder keeps the history. The file returns a Lua table,
-- indented and with its keys in order, so a change to it reads as a diff.
--
-- The notes are in a git repository, and the state keeps the commit that was last published. A
-- change is found by comparing each note with its version in that commit. A publish while a note
-- has changes that are not committed leaves the feed as it was, as a commit is all the state can
-- name, and the next publish from a commit takes in every change since.

local M = {}

local months = { Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6, Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12 }

-- The offsets in minutes of the time zones a dated entry is written in, such as "IST" in the stamp.
local zones = { IST = 330, UTC = 0, GMT = 0, CET = 60, CEST = 120, BST = 60, EST = -300, PST = -480 }

local function xml_escape(text)
	return (text:gsub("[&<>\"]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }))
end

local function now()
	return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

-- The time of a stamp such as "Mon Dec 14 06:10:00 PM IST 2026", in UTC, so items sort by time.
local function stamp_time(stamp)
	local month, day, hour, minute, second, half, zone, year = stamp:match("(%a+)%s+(%d+)%s+(%d+):(%d+):(%d+)%s*(%a*)%s+(%a+)%s+(%d%d%d%d)")
	if not month or not months[month] then
		return now()
	end

	hour = tonumber(hour)
	if half == "PM" and hour < 12 then
		hour = hour + 12
	elseif half == "AM" and hour == 12 then
		hour = 0
	end
	-- os.time reads the fields as local time, so the machine's own offset comes back off.
	local fields = { year = tonumber(year), month = months[month], day = tonumber(day), hour = hour, min = tonumber(minute), sec = tonumber(second) }
	local machine_offset = os.time() - os.time(os.date("!*t"))
	local utc = os.time(fields) + machine_offset - (zones[zone] or 0) * 60
	return os.date("!%Y-%m-%dT%H:%M:%SZ", utc)
end

-- The words of some lines, with all spacing made one space, so a reflow is not a change.
local function words(lines)
	return vim.trim(table.concat(lines, " "):gsub("%s+", " "))
end

-- A heading line without its tag, its tilde, its leader dots and its number.
local function heading_text(line)
	local text = line:gsub("%*[^*%s]+%*", ""):gsub("~%s*$", ""):gsub("%.%.+", "")
	return vim.trim(vim.trim(text):gsub("^%d+[.%d]*%.?%s+", ""))
end

local function summarize(lines, limit)
	local text = words(lines):gsub("|([^|%s]+)[^|]*|", "%1"):gsub("%*(%S+)%*", "%1")
	if #text > limit then
		text = text:sub(1, limit - 3):gsub("%s+%S*$", "") .. "..."
	end
	return text
end

-- Splits a note into its dated entries and its sections. An entry starts at a rule followed by a
-- "@name stamp" line and runs to the next entry or the next section heading. A section runs from
-- its heading to the next one, without the entries inside it. The contents is left out, as it only
-- follows the headings.
local function split(note)
	local lines, headings = note.lines, note.headings
	local entries, in_entry = {}, {}
	local index = 1
	while index <= #lines do
		local stamp = lines[index]:match("^@%S+%s+(.-%d%d%d%d)%s*$")
		if stamp and index > 1 and lines[index - 1]:match("^%-%-%-+%s*$") then
			local last = index
			while lines[last + 1] do
				local next_entry = lines[last + 1]:match("^%-%-%-+%s*$") and lines[last + 2] and lines[last + 2]:match("^@%S+%s+.-%d%d%d%d%s*$")
				-- A section heading starts at the left edge, where an entry's own heading is centred.
				local next_section = headings[last] and headings[last] <= 2 and not lines[last + 1]:match("^%s")
				if next_entry or next_section or lines[last + 1]:match("^vim:") then
					break
				end
				last = last + 1
			end

			local body = {}
			for row = index + 1, last do
				table.insert(body, lines[row])
			end
			local title_row = index + 1
			while lines[title_row] and lines[title_row]:match("^%s*$") do
				title_row = title_row + 1
			end
			local rest = {}
			for row = title_row + 1, last do
				table.insert(rest, lines[row])
			end
			table.insert(entries, {
				stamp = stamp,
				title = lines[title_row] and heading_text(lines[title_row]) or stamp,
				summary = summarize(rest, 200),
				text = words(body),
			})
			for row = index - 1, last do
				in_entry[row] = true
			end
			index = last + 1
		else
			index = index + 1
		end
	end

	local sections, order = {}, {}
	local name = "Introduction"
	local function section(key)
		if not sections[key] then
			sections[key] = {}
			table.insert(order, key)
		end
		return sections[key]
	end

	for row, line in ipairs(lines) do
		if not in_entry[row] and not line:match("^vim:") and row > 1 then
			if headings[row - 1] then
				name = heading_text(line)
			end
			if name ~= "CONTENTS" then
				table.insert(section(name), line)
			end
		end
	end

	local result = {}
	for _, key in ipairs(order) do
		result[key] = { text = words(sections[key]), lines = sections[key] }
	end
	for _, entry in ipairs(entries) do
		result["entry " .. entry.stamp] = { text = entry.text, lines = { entry.text } }
	end

	return result, order, entries
end

-- The state in feed-state.lua in root, or in feed-state.json, where it was kept before: { items,
-- published }, with published the commit that was last published. A state written before the
-- commit was kept holds the sections of each note in notes instead.
local function read_state(root)
	local state
	local chunk = loadfile(vim.fs.joinpath(root, "feed-state.lua"))
	if chunk then
		-- The file is a table and nothing more, so it runs with no globals.
		local ok, value = pcall(setfenv(chunk, {}))
		state = ok and value or nil
	else
		local file = io.open(vim.fs.joinpath(root, "feed-state.json"), "rb")
		if file then
			local ok, value = pcall(vim.json.decode, file:read("*a"))
			file:close()
			state = ok and value or nil
		end
	end
	if type(state) ~= "table" then
		return { notes = {}, items = {} }
	end
	state.notes = state.notes or {}
	state.items = state.items or {}
	return state
end

local lua_keywords = {}
for word in ("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"):gmatch("%a+") do
	lua_keywords[word] = true
end

-- A value as Lua source, a table with one entry on each line, its keys in order and nested tables
-- indented under it, and a string on one line with its control characters escaped.
local function lua_source(value, indent)
	if type(value) == "string" then
		local escapes = { ["\\"] = "\\\\", ['"'] = '\\"', ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
		return '"' .. value:gsub('[%c"\\]', function(char)
			return escapes[char] or ("\\%03d"):format(char:byte())
		end) .. '"'
	elseif type(value) ~= "table" then
		return (type(value) == "number" or type(value) == "boolean") and tostring(value) or "nil"
	elseif next(value) == nil then
		return "{}"
	end

	local inner = indent .. "  "
	local entries = {}
	if vim.islist(value) then
		for _, item in ipairs(value) do
			table.insert(entries, inner .. lua_source(item, inner))
		end
	else
		local keys = vim.tbl_keys(value)
		table.sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)
		for _, key in ipairs(keys) do
			local bare = type(key) == "string" and key:match("^[%a_][%w_]*$") and not lua_keywords[key]
			local name = bare and key or "[" .. lua_source(key, inner) .. "]"
			table.insert(entries, inner .. name .. " = " .. lua_source(value[key], inner))
		end
	end
	return "{\n" .. table.concat(entries, ",\n") .. ",\n" .. indent .. "}"
end

-- Writes the state to feed-state.lua in root, in place of a feed-state.json kept before.
local function write_state(root, state)
	local file = assert(io.open(vim.fs.joinpath(root, "feed-state.lua"), "wb"))
	file:write("return " .. lua_source(state, "") .. "\n")
	file:close()
	os.remove(vim.fs.joinpath(root, "feed-state.json"))
end

local function changed_lines(old, new)
	local hunks = vim.diff(table.concat(old, "\n") .. "\n", table.concat(new, "\n") .. "\n", { result_type = "indices" })
	local added, removed = 0, 0
	for _, hunk in ipairs(hunks or {}) do
		removed = removed + hunk[2]
		added = added + hunk[4]
	end
	return added, removed
end

-- Runs git in root and returns its output, or nil when it fails.
local function git(root, args)
	local result = vim.system(vim.list_extend({ "git", "-C", root }, args), { text = true }):wait()
	return result.code == 0 and result.stdout or nil
end

-- The path of a note's file, from root.
local function note_path(rel)
	return rel == "" and "index.txt" or (rel .. "/index.txt")
end

-- Adds the items for the notes as they are now to the state, comparing each with its version in
-- the commit last published. read_old reads the lines of a note's file as the notes are read,
-- and gives { lines, headings, private }.
local function add_items(root, state, notes, read_old)
	-- The sections of a note as last published, or nil for a note that was not. The sections a
	-- state kept before the commit was kept serve once.
	local function published_sections(rel)
		if not state.published then
			return state.notes[rel] and state.notes[rel].sections
		end
		local text = git(root, { "show", state.published .. ":./" .. note_path(rel) })
		local old = text and read_old(vim.split(text:gsub("\n$", ""), "\n", { plain = true }))
		return old and not old.private and (split(old)) or nil
	end
	local items_by_id = {}
	for _, item in ipairs(state.items) do
		items_by_id[item.id] = item
	end

	local function add(item)
		if items_by_id[item.id] then
			for key, value in pairs(item) do
				items_by_id[item.id][key] = value
			end
		else
			items_by_id[item.id] = item
			table.insert(state.items, item)
		end
	end

	local today = os.date("!%Y-%m-%d")
	for _, note in ipairs(notes) do
		local sections, order, entries = split(note)
		local before = published_sections(note.rel)

		if not before then
			add({ id = note.url .. "#note", rel = note.rel, title = note.title, summary = note.description, link = note.url, updated = note.changed })
		end

		local known = before or {}
		local new_entries = {}
		for _, entry in ipairs(entries) do
			local key = "entry " .. entry.stamp
			if not known[key] then
				new_entries[key] = true
				add({ id = note.url .. "#entry-" .. entry.stamp:gsub("[^%w]+", "-"), rel = note.rel, title = note.title .. ": " .. entry.title, summary = entry.summary, link = note.url, updated = stamp_time(entry.stamp) })
			end
		end

		if before then
			local names, added, removed = {}, 0, 0
			for _, key in ipairs(order) do
				local old = known[key]
				if not old then
					table.insert(names, "new section " .. key)
				elseif old.text ~= sections[key].text then
					local plus, minus = changed_lines(old.lines or {}, sections[key].lines)
					added, removed = added + plus, removed + minus
					table.insert(names, key)
				end
			end
			for key, old in pairs(known) do
				if not sections[key] and not key:match("^entry ") then
					table.insert(names, "removed section " .. key)
				elseif key:match("^entry ") and sections[key] and old.text ~= sections[key].text then
					table.insert(names, key:gsub("^entry ", "entry of "))
				end
			end

			if #names > 0 then
				local id = note.url .. "#update-" .. today
				local previous = items_by_id[id]
				local seen = {}
				for _, part in ipairs(previous and previous.sections or {}) do
					seen[part] = true
				end
				local all = vim.deepcopy(previous and previous.sections or {})
				for _, part in ipairs(names) do
					if not seen[part] then
						table.insert(all, part)
					end
				end
				added = added + (previous and previous.added or 0)
				removed = removed + (previous and previous.removed or 0)
				local summary = ("Changed: %s. +%d -%d lines."):format(table.concat(all, ", "), added, removed)
				add({ id = id, rel = note.rel, title = note.title .. ": updated", summary = summary, link = note.url, updated = now(), sections = all, added = added, removed = removed })
			end
		end
	end

	-- Items of the same time go in the order of their ids, so the state comes out the same each time.
	table.sort(state.items, function(a, b)
		if a.updated ~= b.updated then
			return a.updated > b.updated
		end
		return a.id < b.id
	end)
end

-- Updates feed-state.lua in root with the notes as they are now, when they are committed, and
-- writes feed.xml into out. Each note is { rel, title, url, lines, headings, description, changed },
-- headings a map from a zero based row to its level, and changed the time of the file in Atom's
-- form. read_old reads the lines of a note's file as the notes are read, and gives { lines,
-- headings, private }.
function M.update(root, out, config, notes, read_old)
	local state = read_state(root)
	local public = {}
	for _, note in ipairs(notes) do
		public[note.rel] = true
	end

	-- Only the public notes count, so a private note can stay uncommitted.
	local status = { "status", "--porcelain", "--untracked-files=all", "--" }
	for _, note in ipairs(notes) do
		table.insert(status, note_path(note.rel))
	end
	local head = git(root, { "rev-parse", "--verify", "--quiet", "HEAD" })
	local uncommitted = head and git(root, status)
	if not head then
		vim.notify("Publish: the notes are not in a git repository with a commit, so the feed is left as it was", vim.log.levels.WARN)
	elseif uncommitted ~= "" then
		vim.notify("Publish: a note has changes that are not committed, so the feed is left as it was", vim.log.levels.WARN)
	else
		if state.published and not git(root, { "cat-file", "-e", state.published .. "^{commit}" }) then
			vim.notify("Publish: the commit last published is gone, so every note counts as new", vim.log.levels.WARN)
		end
		add_items(root, state, notes, read_old)
		state.published = vim.trim(head)
		state.notes = nil
		write_state(root, state)
	end

	-- A note that turned private takes its items out of the feed, though the state keeps them.
	local base = config.url:gsub("/$", "")
	local lines = {
		'<?xml version="1.0" encoding="utf-8"?>',
		'<feed xmlns="http://www.w3.org/2005/Atom">',
		("  <title>%s</title>"):format(xml_escape(config.name or base)),
		('  <link href="%s/"/>'):format(xml_escape(base)),
		('  <link rel="self" href="%s/feed.xml"/>'):format(xml_escape(base)),
		("  <id>%s/</id>"):format(xml_escape(base)),
		("  <updated>%s</updated>"):format(state.items[1] and state.items[1].updated or now()),
	}
	for _, item in ipairs(state.items) do
		if public[item.rel] then
			vim.list_extend(lines, {
				"  <entry>",
				("    <title>%s</title>"):format(xml_escape(item.title)),
				('    <link href="%s"/>'):format(xml_escape(item.link)),
				("    <id>%s</id>"):format(xml_escape(item.id)),
				("    <updated>%s</updated>"):format(item.updated),
				("    <summary>%s</summary>"):format(xml_escape(item.summary or "")),
				"  </entry>",
			})
		end
	end
	table.insert(lines, "</feed>")

	local feed = assert(io.open(vim.fs.joinpath(out, "feed.xml"), "wb"))
	feed:write(table.concat(lines, "\n") .. "\n")
	feed:close()
end

return M
