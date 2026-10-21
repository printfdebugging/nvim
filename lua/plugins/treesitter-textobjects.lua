local nvim_treesitter_textobjects = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-treesitter-textobjects")

return {
  dir = nvim_treesitter_textobjects,
  config = function()
    -- configuration
    require("nvim-treesitter-textobjects").setup({
      move = {
        set_jumps = true,
      },
    })

    vim.keymap.set({ "n", "x", "o" }, "<M-h>", function()
      require("nvim-treesitter-textobjects.move").goto_previous_start({
        "@function.outer",
      }, "textobjects")
    end)
    vim.keymap.set({ "n", "x", "o" }, "<M-l>", function()
      require("nvim-treesitter-textobjects.move").goto_next_start({
        "@function.outer",
      }, "textobjects")
    end)

    vim.keymap.set({ "n", "x", "o" }, "<M-k>", function()
      require("nvim-treesitter-textobjects.move").goto_previous_start({
        "@class.outer",
      }, "textobjects")
    end)
    vim.keymap.set({ "n", "x", "o" }, "<M-j>", function()
      require("nvim-treesitter-textobjects.move").goto_next_start({
        "@class.outer",
      }, "textobjects")
    end)
  end,
}
