----------------------------------------------------------------------
-- MIT License
-- Copyright (c) 2025 Sahil Gautam <printfdebugging@gmail.com>
-- See LICENSE file in the project root for
----------------------------------------------------------------------

local M = {}

local function live_multigrep(opts)
   local pickers = require("telescope.pickers")
   local finders = require("telescope.finders")
   local make_entry = require("telescope.make_entry")
   local conf = require("telescope.config").values

   opts = opts or {}
   opts.cwd = opts.cwd or vim.uv.cwd()
   local finder = finders.new_async_job({
      command_generator = function(prompt)
         if not prompt or prompt == "" then
            return nil
         end

         local pieces = vim.split(prompt, "  ")
         local args = { "rg" }
         if pieces[1] then
            table.insert(args, "-e")
            table.insert(args, pieces[1])
         end

         if pieces[2] then
            table.insert(args, "-g")
            table.insert(args, pieces[2])
         end
         return vim.tbl_flatten({
            args,
            {
               "--color=never",
               "--hidden",
               "--no-heading",
               "--with-filename",
               "--line-number",
               "--column",
               "--smart-case",
            },
         })
      end,
      entry_maker = make_entry.gen_from_vimgrep(opts),
      cwd = opts.cwd,
   })

   pickers
      .new(opts, {
         debounce = 100,
         prompt_title = "Multi Grep",
         finder = finder,
         previewer = conf.grep_previewer(opts),
         sorter = require("telescope.sorters").empty(),
      })
      :find()
end

telescope_last = 0
function M.telescopeResume()
   if telescope_last == 0 then
      telescope_last = 1
      live_multigrep()
   else
      require("telescope.builtin").resume()
   end
end

function M.telescopeCleanResume()
   telescope_last = 1
   live_multigrep()
end

function M.showManPage()
   local name = vim.fn.input("man: ")
   if name == "" or pcall(vim.cmd, "Man 3p" .. name) or pcall(vim.cmd, "Man " .. name) then
      return
   end
end

function M.manOrHoverDoc()
   local word_under_cursor = vim.fn.expand("<cword>")
   if
      word_under_cursor == ""
      or pcall(vim.cmd, "Man 3p" .. word_under_cursor)
      or pcall(vim.cmd, "Man " .. word_under_cursor)
      or vim.cmd("Lspsaga hover_doc")
   then
      return
   end
end

function M.custom_tabclose()
   if vim.fn.tabpagenr() == 1 then
      print("You cannot close the first tab!")
   else
      vim.cmd("tabclose")
   end
end

-- https://stackoverflow.com/a/79624543
function matchExt(str, suffixes)
   for _, suffix in ipairs(suffixes) do
      if #str >= #suffix then
         if str:sub(#str - #suffix + 1) == suffix then
            return true, suffix
         end
      end
   end
   return false, nil
end

-- The size to show an image at, fitted inside the given bounds with the aspect ratio kept. An
-- image already smaller than the bounds keeps its own size. Either bound may be nil, which leaves
-- that side unlimited.
function _getImgDimsWithinBounds(maxWidth, maxHeight, imageAbsolutePath)
   local imgWidth = tonumber(vim.fn.system("identify -format %w " .. imageAbsolutePath))
   local imgHeight = tonumber(vim.fn.system("identify -format %h " .. imageAbsolutePath))
   if not imgWidth or not imgHeight or imgWidth == 0 or imgHeight == 0 then
      return maxWidth or 1000, maxHeight or 1000
   end

   local width = imgWidth
   if maxWidth and maxWidth < width then
      width = maxWidth
   end
   local height = math.ceil(width * (imgHeight / imgWidth))

   -- A tall image can still be over the height bound once the width fits, so fit it the other way
   -- round as well.
   if maxHeight and maxHeight < height then
      height = maxHeight
      width = math.ceil(height * (imgWidth / imgHeight))
   end

   return width, height
end

-- Open an image from the assets directory beside the current file. maxWidth and maxHeight bound
-- the window it gets, and with both left out the width falls back to 1000.
function M.openRelImage(imgRelPath, maxWidth, maxHeight)
   local fileDir = vim.fn.expand("%:h") .. "/assets/"
   local imgPath = vim.fs.joinpath(fileDir, imgRelPath)
   local file = io.open(imgPath, "r")
   if file == nil then
      print(imgPath .. " -- does not exist.")
      return
   end

   io.close(file)

   if not maxWidth and not maxHeight then
      maxWidth = 1000
   end

   local winWidth, winHeight = _getImgDimsWithinBounds(maxWidth, maxHeight, imgPath)
   vim.fn.system(
      "feh"
         .. " --title floating --image-bg black  -Z --scale-down --geometry "
         .. winWidth
         .. "x"
         .. winHeight
         .. " "
         .. vim.fn.shellescape(imgPath)
   )
end

-- Extensions of files that hold source, opened at a position rather than as a wiki page. The wiki
-- pages themselves are .txt, which is why that one is absent.
local sourceExtensions = {}
for _, ext in ipairs({
   "c",
   "h",
   "cc",
   "cpp",
   "cxx",
   "hpp",
   "hxx",
   "inl",
   "m",
   "mm",
   "idl",
   "sdi",
   "hrc",
   "src",
   "js",
   "jsx",
   "mjs",
   "cjs",
   "ts",
   "tsx",
   "json",
   "css",
   "scss",
   "less",
   "html",
   "htm",
   "xml",
   "xsl",
   "xslt",
   "ui",
   "svg",
   "py",
   "lua",
   "vim",
   "sh",
   "bash",
   "zsh",
   "fish",
   "pl",
   "pm",
   "rb",
   "php",
   "tcl",
   "awk",
   "sed",
   "rs",
   "go",
   "java",
   "kt",
   "kts",
   "scala",
   "cs",
   "swift",
   "dart",
   "hs",
   "ml",
   "ex",
   "exs",
   "erl",
   "zig",
   "nim",
   "jl",
   "r",
   "f90",
   "mk",
   "mak",
   "make",
   "am",
   "ac",
   "m4",
   "cmake",
   "gradle",
   "bzl",
   "ninja",
   "spec",
   "sql",
   "yaml",
   "yml",
   "toml",
   "ini",
   "conf",
   "cfg",
   "env",
   "service",
   "diff",
   "patch",
   "s",
   "asm",
   "ll",
   "proto",
   "thrift",
   "graphql",
   "properties",
}) do
   sourceExtensions[ext] = true
end

-- Source files whose whole name carries the type.
local sourceNames = {
   ["Makefile"] = true,
   ["makefile"] = true,
   ["GNUmakefile"] = true,
   ["Dockerfile"] = true,
   ["Kconfig"] = true,
   ["CMakeLists.txt"] = true,
}

-- The bar wrapped link the cursor sits in, read out of the current line. Bars are paired off from
-- the left, and the cursor belongs to a pair when it is on either bar or anywhere between them, so
-- a line can hold several links. The result is nil when the cursor is outside every pair.
local function linkUnderCursor()
   local line = vim.api.nvim_get_current_line()
   local column = vim.api.nvim_win_get_cursor(0)[2] + 1

   local bars = {}
   local at = line:find("|", 1, true)
   while at do
      bars[#bars + 1] = at
      at = line:find("|", at + 1, true)
   end

   for index = 1, #bars - 1, 2 do
      local opening, closing = bars[index], bars[index + 1]
      if column >= opening and column <= closing then
         return line:sub(opening + 1, closing - 1)
      end
   end
   return nil
end

-- A link body is an anchor followed by any number of key=value fields. Spaces separate the pieces
-- and = separates a key from its value, so a path, an image or a tag reads the same way:
--    |~/repos/monorepo/engine/sd/source/ui/view/drviews1.cxx line=120 symbol=FuSelection|
--    |diagram.png width=600|
--    |coda-quit-button|
-- A piece that is only digits counts as the line, so |main.c 200| says the same as
-- |main.c line=200|. Fields this function does not know about are still returned, so new ones can
-- be added without changing it.
local function parseLink(inner)
   local anchor = nil
   local fields = {}

   for piece in inner:gmatch("%S+") do
      if not anchor then
         anchor = piece
      else
         local key, value = piece:match("^([%w_]+)=(.*)$")
         if key then
            fields[key] = value
         elseif piece:match("^%d+$") then
            fields.line = piece
         end
      end
   end

   return anchor or "", fields
end

local function isSourcePath(path)
   local name = vim.fn.fnamemodify(path, ":t")
   if sourceNames[name] then
      return true
   end
   local ext = name:match("%.([%w+]+)$")
   return ext ~= nil and sourceExtensions[ext:lower()] == true
end

-- The first readable file among the path under an explicit root, the path as written, and the path
-- taken as relative to the wiki file that holds the link.
local function resolveLinkPath(path, fields)
   local candidates = {}
   if fields.root then
      candidates[#candidates + 1] = vim.fn.expand(fields.root) .. "/" .. path
   end
   candidates[#candidates + 1] = vim.fn.expand(path)
   local here = vim.fn.expand("%:p:h")
   if here ~= "" then
      candidates[#candidates + 1] = here .. "/" .. path
   end

   for _, candidate in ipairs(candidates) do
      if vim.fn.filereadable(candidate) == 1 then
         return candidate
      end
   end
   return nil
end

-- The line holding the symbol, taking the occurrence closest to the line the link names, so the
-- jump still lands on it after the file has been edited above.
local function findSymbolLine(symbol, near)
   local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
   local best, bestDistance = nil, math.huge
   for index, text in ipairs(lines) do
      if text:find(symbol, 1, true) then
         local distance = near and math.abs(index - near) or index
         if distance < bestDistance then
            best, bestDistance = index, distance
         end
      end
   end
   return best
end

-- Open a source file that exists at the position the link names. A path that is not readable is
-- reported and left alone, so nothing is created for a link that has gone stale.
local function openSourceAtPosition(path, fields)
   local file = resolveLinkPath(path, fields)
   if not file then
      print("cannot find " .. path)
      return
   end

   vim.cmd("tabedit " .. vim.fn.fnameescape(file))

   local line = tonumber(fields.line)
   local symbol = fields.symbol or fields.sym
   if symbol then
      local found = findSymbolLine(symbol, line)
      if found then
         line = found
      else
         print("symbol " .. symbol .. " not found, going to the line instead")
      end
   end

   if not line then
      return
   end

   local target = math.max(1, math.min(line, vim.api.nvim_buf_line_count(0)))
   local column = 0
   if symbol then
      local text = vim.api.nvim_buf_get_lines(0, target - 1, target, false)[1] or ""
      local at = text:find(symbol, 1, true)
      column = at and at - 1 or 0
   end

   vim.api.nvim_win_set_cursor(0, { target, column })
   vim.cmd("normal! zvzz")
end

function M.gotoDefinition()
   require("telescope.builtin").lsp_definitions({
      jump_type = "tab",
      force_action = true,
   })
end

-- A help buffer has links rather than code, so the same key follows the link there and asks the
-- language server for a definition everywhere else.
function M.followWikiLinkOrGotoDefinition()
   if vim.bo.filetype == "help" then
      M.followWikiLink()
      return
   end

   M.gotoDefinition()
end

function M.followWikiLink()
   -- The bars are what a link looks like, and the word under the cursor stands in when the cursor
   -- is not inside a pair of them.
   local inner = linkUnderCursor() or vim.fn.expand("<cword>")
   if inner == "" then
      print("no link or word under cursor")
      return
   end

   -- A hyperlink goes to the browser whole, ahead of any reading of it as an anchor and fields.
   if inner:sub(1, 8) == [[https://]] or inner:sub(1, 7) == [[http://]] then
      vim.fn.system("xdg-open " .. inner)
      return
   end

   local path, fields = parseLink(inner)

   -- if its an image, open it with feh
   if matchExt(path, { ".png", ".jpg", ".jpeg" }) then
      print("word ends with an image extension, opening an image")
      M.openRelImage(path, tonumber(fields.width), tonumber(fields.height))
      return
   end

   -- if it names a source file, open it and go to the line or the symbol
   if isSourcePath(path) then
      openSourceAtPosition(path, fields)
      return
   end

   -- if none of those, open with helptags
   local ok = pcall(vim.cmd, "helptags .")
   if not ok then
      print("helptags failed ")
      return
   end

   ok = pcall(vim.cmd, "tab tag " .. path)
   if ok then
      print("found tag " .. path)
      return
   end

   local separator = package.config:sub(1, 1)
   local page = path .. separator .. "index.txt"

   if vim.fn.filereadable(page) == 0 then
      local dir = vim.fn.fnamemodify(page, ":h")
      if vim.fn.isdirectory(dir) == 0 then
         vim.fn.mkdir(dir, "p")
      end

      local file = io.open(page, "w")
      if file then
         file:write("*" .. path .. "*\n\n\n")
         file:write("vim:ft=help")
         file:close()
      end
   end

   vim.cmd("tabedit " .. vim.fn.fnameescape(page))
end

local jobsByLocalBuf = {}

local function attachCcLoclist(locbuf)
   vim.keymap.set("n", "<C-c>", function()
      local jobId = jobsByLocalBuf[locbuf]
      if jobId then
         vim.fn.jobstop(jobId)
         jobsByLocalBuf[locbuf] = nil
         vim.notify("Job stopped", vim.log.levels.INFO)
      end
   end, { buffer = locbuf, silent = true })
end

function runCmdInLocList(cmd)
   vim.fn.setloclist(0, {}, " ", { items = {} })
   vim.cmd.lopen()
   -- vim.cmd.resize(15)
   vim.cmd("wincmd L")

   vim.wo.number = false
   vim.wo.relativenumber = false
   vim.wo.signcolumn = "no"
   vim.wo.winfixheight = true

   local locListId = vim.api.nvim_get_current_buf()
   local jobId = vim.fn.jobstart(cmd, {
      stdout_buffered = false,
      stderr_buffered = false,

      on_stdout = function(_, data)
         if not data then
            return
         end
         for _, line in ipairs(data) do
            if line ~= "" then
               vim.fn.setloclist(0, {}, "a", {
                  lines = { line },
                  efm = vim.o.errorformat,
               })
               vim.cmd("$")
            end
         end
      end,

      on_stderr = function(_, data)
         if not data then
            return
         end
         for _, line in ipairs(data) do
            if line ~= "" then
               vim.fn.setloclist(0, {}, "a", {
                  lines = { line },
                  efm = vim.o.errorformat,
               })
               vim.cmd("$")
            end
         end
      end,

      on_exit = function()
         jobsByLocalBuf[locListId] = nil
      end,
   })

   jobsByLocalBuf[locListId] = jobId
   attachCcLoclist(locListId)
end

function M.buildProject()
   local pwd = vim.fn.getcwd()
   if vim.uv.fs_stat(pwd .. "/Makefile") or vim.uv.fs_stat(pwd .. "/makefile") then
      runCmdInLocList({
         "make",
         "VERBOSE=1",
         "-j 32",
         "build",
      })
   else
      print("ERROR: Makefile not found")
   end
end

local programsFile = os.getenv("HOME") .. "/.local/state/nvim/programs.lua"

local function readPrograms()
   local ok, programs = pcall(dofile, programsFile)
   return ok and programs or {}
end

function M.runProject()
   local pwd = vim.fn.getcwd()
   if vim.uv.fs_stat(pwd .. "/Makefile") or vim.uv.fs_stat(pwd .. "/makefile") then
      local cmd = { "make", "VERBOSE=1", "-j 32", "run" }
      local program = readPrograms()[pwd]
      if program then
         table.insert(cmd, "PROGRAM=" .. program)
      end
      runCmdInLocList(cmd)
   else
      print("ERROR: Makefile not found")
   end
end

function M.runProjectWasm()
   local pwd = vim.fn.getcwd()
   if vim.uv.fs_stat(pwd .. "/Makefile") or vim.uv.fs_stat(pwd .. "/makefile") then
      runCmdInLocList({
         "make",
         "VERBOSE=1",
         "-j 32",
         "run-wasm",
      })
   else
      print("ERROR: Makefile not found")
   end
end

function M.cleanProject()
   local pwd = vim.fn.getcwd()
   if vim.uv.fs_stat(pwd .. "/Makefile") or vim.uv.fs_stat(pwd .. "/makefile") then
      runCmdInLocList({
         "make",
         "VERBOSE=1",
         "-j 32",
         "clean",
      })
   else
      print("ERROR: Makefile not found")
   end
end

function M.references()
   local function on_list(options)
      vim.fn.setloclist(0, {}, " ", options)
      vim.cmd.lopen()
      -- vim.cmd.resize(15)
      vim.cmd("wincmd L")
   end

   vim.lsp.buf.references(nil, {
      on_list = on_list,
      loclist = true,
   })
end

function M.execute_current_file()
   local file_extension = vim.fn.expand("%:e")
   if file_extension == "cpp" then
      vim.cmd(
         "!g++ -std=c++20 -Wall -Weffc++ -Wextra -Wconversion -Wsign-conversion -Wshadow -pedantic-errors  % -o exe && ./exe"
      )
   elseif file_extension == "c" then
      vim.cmd("!gcc -Wall -Wextra -Wconversion -Wsign-conversion -Wshadow -pedantic-errors  % -o exe && ./exe")
   elseif file_extension == "cxx" then
      vim.cmd(
         "!g++ -std=c++20 -Wall -Weffc++ -Wextra -Wconversion -Wsign-conversion -Wshadow -pedantic-errors  % -o exe && ./exe"
      )
   elseif file_extension == "py" then
      vim.cmd("!python %")
   elseif file_extension == "lua" then
      vim.cmd("!lua %")
   elseif file_extension == "go" then
      vim.cmd("!go run .")
   elseif file_extension == "sh" then
      vim.cmd("!sh %")
   elseif file_extension == "js" then
      vim.cmd("!node %")
   elseif file_extension == "yaml" then
      vim.cmd("!yaml-parser %")
   elseif file_extension == "yml" then
      vim.cmd("!yaml-parser %")
   elseif file_extension == "md" then
      vim.cmd(":MdEval")
   elseif file_extension == "java" then
      local filename = vim.fn.expand("%:t")
      local bytecode = string.gsub(filename, ".java", "")
      vim.cmd("!cd code/ && javac %:t && java " .. bytecode .. " && rm *.class")
   else
      print("Unsupported file type")
   end
end

local tabletostr = function(tbl)
   local result = "{\n"
   for k, v in pairs(tbl) do
      if type(k) == "string" then
         result = result .. '["' .. k .. '"]' .. "="
      end
      if type(v) == "string" then
         result = result .. '"' .. v .. '"'
      end
      result = result .. ",\n"
   end
   return result .. "}"
end

local writeTableToFile = function(tbl, file)
   local fwrite = io.open(file, "w+")
   if fwrite then
      fwrite:write("return " .. tabletostr(tbl))
      fwrite:close()
   end
end

function M.selectProgramForCwd()
   local cwd = vim.fn.getcwd()
   local choiceFile = vim.fn.tempname()
   local width = 50
   local height = 15
   local buf = vim.api.nvim_create_buf(false, true)
   local win = vim.api.nvim_open_win(buf, true, {
      relative = "editor",
      width = width,
      height = height,
      row = math.floor((vim.o.lines - height) / 2),
      col = math.floor((vim.o.columns - width) / 2),
   })

   vim.fn.jobstart(
      "find build/Debug/bin -maxdepth 1 -type f -perm -u+x -printf '%f\\n' | fzf"
         .. " --color=marker:#d08770,fg+:#002b36,bg+:#657b83,prompt:#bf616a"
         .. " --layout=reverse --border sharp --info=inline --prompt='target: ' > "
         .. vim.fn.shellescape(choiceFile),
      {
         term = true,
         on_exit = function(_, code)
            pcall(vim.api.nvim_win_close, win, true)
            local choice = vim.fn.filereadable(choiceFile) == 1 and vim.fn.readfile(choiceFile)[1]
            os.remove(choiceFile)
            if code == 0 and choice and choice ~= "" then
               local programs = readPrograms()
               programs[cwd] = cwd .. "/build/Debug/bin/" .. choice
               writeTableToFile(programs, programsFile)
            end
         end,
      }
   )

   -- Every terminal gets the mappings from toggle-term.lua, and here the keys belong to fzf.
   for _, map in ipairs(vim.api.nvim_buf_get_keymap(buf, "t")) do
      vim.api.nvim_buf_del_keymap(buf, "t", map.lhs)
   end

   vim.cmd.startinsert()
end

M.getProgramPathForCwd = function()
   local path = os.getenv("HOME") .. "/.local/state/nvim/programs.lua"
   local paths
   local cwd = vim.fn.getcwd()

   local fread = io.open(path, "r")
   if not fread then
      local fwrite = io.open(path, "w")
      if not fwrite then
         print("file " .. path .. " not found and couldn't be created")
         return vim.fn.input("Path to executable: ", cwd .. "/", "file")
      end
      fwrite:write("return {}")
      fwrite:close()
      fread = io.open(path, "r")
   end

   if fread then
      paths = dofile(path)
      if paths[cwd] ~= nil then
         newpath = vim.fn.input("Path to executable: ", paths[cwd], "file")
      else
         newpath = vim.fn.input("Path to executable: ", cwd .. "/", "file")
      end

      if newpath ~= "" and paths[cwd] ~= newpath then
         paths[cwd] = newpath
         writeTableToFile(paths, path)
      end

      fread:close()
      return newpath
   end
   return vim.fn.input("Path to executable: ", cwd .. "/", "file")
end

function M.startGdbAtCurrentLine()
   local filename = vim.fn.expand("%:p")
   local linenumber, _ = unpack(vim.api.nvim_win_get_cursor(0))
   local programfile = M.getProgramPathForCwd()
   local cmd = string.format("gdb --eval-command='break %s:%d' %s", filename, linenumber, programfile)
   vim.fn.jobstart({ "tmux", "new-window", cmd }, { detach = true })
end

return M
