local markdown_preview_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "markdown-preview.nvim")

local function ensure_installed()
   local app = vim.fs.joinpath(markdown_preview_dir, "app")
   -- binary mode: install.sh drops a bin/ dir
   if vim.fn.isdirectory(vim.fs.joinpath(app, "bin")) == 1 then
      return
   end
   -- node mode: yarn install populates node_modules
   if vim.fn.isdirectory(vim.fs.joinpath(app, "node_modules")) == 1 then
      return
   end

   if vim.fn.executable("npx") == 1 then
      vim.notify("installing markdown-preview deps...")
      vim.system({ "npx", "--yes", "yarn", "install" }, { cwd = app }):wait()
   else
      vim.fn["mkdp#util#install"]()
   end
end

return {
   dir = markdown_preview_dir,
   cmd = { "MarkdownPreviewToggle", "MarkdownPreview", "MarkdownPreviewStop" },
   ft = { "markdown" },
   build = function()
      vim.cmd([[Lazy load markdown-preview.nvim]])
      ensure_installed()
   end,
   init = function()
      vim.g.mkdp_filetypes = { "markdown" }
   end,
   config = ensure_installed,
}
