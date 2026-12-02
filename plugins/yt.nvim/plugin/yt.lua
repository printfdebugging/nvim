if vim.g.loaded_yt then
	return
end
vim.g.loaded_yt = true

vim.api.nvim_create_user_command("Yt", function()
	require("yt").toggle()
end, { desc = "Open the yt.nvim view, or go back from it" })
