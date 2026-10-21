local conform_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "conform.nvim")

return {
   dir = conform_dir,
   opts = {},
   config = function()
      require("conform").setup({
         formatters_by_ft = {
            lua = { "stylua" },
            c = { "clang-format" },
            cpp = { "clang-format" },
            glsl = { "clang-format" },
            python = { "isort", "black" },
            typescript = { "prettier" },
            javascript = { "prettier" },
            -- html = { "prettier" },
            -- htmldjango = { "prettier" },
            sh = { "shfmt" },
            bash = { "shfmt" },
            zsh = { "shfmt" },
            capnp = { "clang-format" },
            json = { "prettier" },
            jsonc = { "prettier" },
         },
         default_format_opts = {
            lsp_format = "fallback",
         },
      })
      vim.api.nvim_create_autocmd("BufWritePre", {
         pattern = "*",
         callback = function(args)
            local current_file_path = vim.fn.expand("%:p")
            local excluded_strings = {
               "automate",
               "scratchpad",
               "vendor",
            }
            for _, str in ipairs(excluded_strings) do
               if string.match(current_file_path, str) then
                  return
               end
            end
            require("conform").format({ bufnr = args.buf })
         end,
      })
   end,
}
