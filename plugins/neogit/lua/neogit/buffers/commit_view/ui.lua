local M = {}

local Ui = require("neogit.lib.ui")
local util = require("neogit.lib.util")
local common_ui = require("neogit.buffers.common")

local Diff = common_ui.Diff
local text = Ui.text
local col = Ui.col
local row = Ui.row
local map = util.map

function M.OverviewFile(file)
  return row.tag("OverviewFile") {
    text.highlight("NeogitFilePath")(file.path),
    text("  | "),
    text.highlight("Number")(util.pad_left(file.changes, 5)),
    text("  "),
    text.highlight("NeogitDiffAdditions")(file.insertions),
    text.highlight("NeogitDiffDeletions")(file.deletions),
  }
end

local function commit_header_arg(info)
  if info.oid ~= info.commit_arg then
    return row { text(info.commit_arg .. " "), text.highlight("NeogitObjectId")(info.oid) }
  else
    return row {}
  end
end

local function Person(name, email)
  return {
    text.highlight("NeogitCommitViewName")(name or ""),
    text(" "),
    text.highlight("NeogitCommitViewEmail")("<" .. (email or "") .. ">"),
  }
end

function M.CommitHeader(info)
  return col {
    text.line_hl("NeogitCommitViewHeader")("Commit " .. info.commit_arg),
    commit_header_arg(info),
    row {
      text.highlight("NeogitCommitViewLabel")("Author:     "),
      unpack(Person(info.author_name, info.author_email)),
    },
    row {
      text.highlight("NeogitCommitViewLabel")("AuthorDate: "),
      text.highlight("NeogitCommitViewDate")(info.author_date),
    },
    row {
      text.highlight("NeogitCommitViewLabel")("Committer:  "),
      unpack(Person(info.committer_name, info.committer_email)),
    },
    row {
      text.highlight("NeogitCommitViewLabel")("CommitDate: "),
      text.highlight("NeogitCommitViewDate")(info.committer_date),
    },
  }
end

local function trailer_parts(line)
  return line:match("^([%w-]+)(:%s+)(.+)$")
end

-- Git counts the last paragraph of the message as trailers only when every line in it is a
-- "Key: value" pair, and the title line is never one of them.
local function first_trailer_line(description)
  local first = #description + 1
  for i = #description, 2, -1 do
    if description[i] == "" then
      break
    end
    if not trailer_parts(description[i]) then
      return #description + 1
    end
    first = i
  end

  if first <= #description and description[first - 1] ~= "" then
    return #description + 1
  end

  return first
end

local function TrailerLine(line)
  local key, separator, value = trailer_parts(line)
  local name, email = value:match("^(.-)%s*<([^>]+)>$")
  local value_parts = name and Person(name, email) or { text.highlight("NeogitCommitViewTrailerValue")(value) }

  return row {
    text.highlight("NeogitCommitViewTrailerKey")(key),
    text.highlight("NeogitCommitViewLabel")(separator),
    unpack(value_parts),
  }
end

function M.Description(description)
  local trailers_start = first_trailer_line(description)
  local lines = {}
  for i, line in ipairs(description) do
    if i == 1 then
      table.insert(lines, text.highlight("NeogitCommitViewTitle")(line))
    elseif i >= trailers_start then
      table.insert(lines, TrailerLine(line))
    else
      table.insert(lines, text.highlight("NeogitCommitViewDescription")(line))
    end
  end

  return col(lines, { tag = "Description" })
end

function M.SignatureBlock(signature_block)
  if vim.tbl_isempty(signature_block or {}) then
    return text("")
  end

  return col(
    util.merge(map(signature_block, text.highlight("NeogitCommitViewSignature")), { text("") }),
    { tag = "Signature" }
  )
end

function M.CommitView(info, overview, signature_block, item_filter)
  if item_filter then
    overview.files = util.filter_map(overview.files, function(file)
      if vim.tbl_contains(item_filter, vim.trim(file.path)) then
        return file
      end
    end)

    info.diffs = util.filter_map(info.diffs, function(diff)
      if vim.tbl_contains(item_filter, vim.trim(diff.file)) then
        return diff
      end
    end)
  end

  return {
    M.CommitHeader(info),
    text(""),
    M.Description(info.description),
    text(""),
    M.SignatureBlock(signature_block),
    text(overview.summary),
    col(map(overview.files, M.OverviewFile), { tag = "OverviewFileList" }),
    text(""),
    col(map(info.diffs, Diff), { tag = "DiffList" }),
  }
end

return M
