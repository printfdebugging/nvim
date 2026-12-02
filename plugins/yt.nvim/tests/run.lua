-- Runs one spec file in a fresh Neovim and exits with the number of tests that failed:
--
--   nvim --headless --clean -l tests/run.lua tests/library_spec.lua
--
-- A spec calls describe(), it() and before_each(), and checks with the helpers in tests/helpers.lua.

local root = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(arg[0], ":p"))))
vim.opt.runtimepath:prepend(root)
package.path = vim.fs.joinpath(root, "tests", "?.lua") .. ";" .. package.path

local tests = {}
local scopes = { { name = nil, before = {} } }

function _G.describe(name, body)
	table.insert(scopes, { name = name, before = {} })
	body()
	table.remove(scopes)
end

function _G.before_each(body)
	table.insert(scopes[#scopes].before, body)
end

function _G.it(name, body)
	local names, before = {}, {}
	for _, scope in ipairs(scopes) do
		if scope.name then
			names[#names + 1] = scope.name
		end
		vim.list_extend(before, scope.before)
	end
	names[#names + 1] = name
	tests[#tests + 1] = { name = table.concat(names, ": "), before = before, body = body }
end

local spec = arg[1]
local loaded, err = loadfile(spec)
if not loaded then
	io.stderr:write(err .. "\n")
	os.exit(1)
end
loaded()

local failed = 0
for _, test in ipairs(tests) do
	local ok, message = xpcall(function()
		for _, before in ipairs(test.before) do
			before()
		end
		test.body()
	end, debug.traceback)
	if ok then
		io.stdout:write("ok      " .. test.name .. "\n")
	else
		failed = failed + 1
		io.stdout:write("FAILED  " .. test.name .. "\n" .. message:gsub("\n", "\n        ") .. "\n")
	end
end
io.stdout:write(("%s: %d passed, %d failed\n"):format(vim.fs.basename(spec), #tests - failed, failed))
os.exit(failed)
