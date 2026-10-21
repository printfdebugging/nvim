local compiler_explorer_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "compiler-explorer.nvim")

return {
   dir = compiler_explorer_dir,
   config = function()
      require("compiler-explorer").setup({
         url = "https://godbolt.org",
         infer_lang = true, -- Try to infer possible language based on file extension.
         line_match = {
            highlight = true, -- highlight the matching line(s) in the other buffer.
            jump = true, -- move the cursor in the other buffer to the first matching line.
         },
         open_qflist = false, --  Open qflist after compilation if there are diagnostics.
         split = "split", -- How to split the window after the second compile (split/vsplit).
         compiler_flags = "", -- Default flags passed to the compiler.
         job_timeout_ms = 25000, -- Timeout for libuv job in milliseconds.
         languages = { -- Language specific default compiler/flags
            c = {
               compiler = "g121",
               compiler_flags = "",
            },
         },
      })
   end,
}
