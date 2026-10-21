local options = {
  wrap = false,
}

for key, value in pairs(options) do
  vim.opt[key] = value
end

vim.cmd("wincmd L")
