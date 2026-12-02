local nvim_lspconfig_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-lspconfig")
local cmp_nvim_lsp_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "cmp-nvim-lsp")
local cmp_buffer_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "cmp-buffer")
local cmp_path_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "cmp-path")
local cmp_cmdline_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "cmp-cmdline")
local nvim_cmp_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-cmp")
local lua_snip_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "LuaSnip")
local cmp_luasnip_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "cmp_luasnip")
local lspkind_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "lspkind.nvim")
local lspsaga_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "lspsaga.nvim")
local mason_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mason.nvim")

return {
	dir = nvim_cmp_dir,
	event = "VeryLazy",
	dependencies = {
		{ dir = mason_dir },
		{ dir = nvim_lspconfig_dir },
		{ dir = cmp_nvim_lsp_dir },
		{ dir = cmp_buffer_dir },
		{ dir = cmp_path_dir },
		{ dir = cmp_cmdline_dir },
		{ dir = nvim_cmp_dir },
		{ dir = lua_snip_dir },
		{ dir = cmp_luasnip_dir },
		{ dir = lspkind_dir },
		{ dir = lspsaga_dir },
	},

	config = function()
		local has_words_before = function()
			unpack = unpack or table.unpack
			local line, col = unpack(vim.api.nvim_win_get_cursor(0))
			return col ~= 0 and vim.api.nvim_buf_get_lines(0, line - 1, line, true)[1]:sub(col, col):match("%s") == nil
		end

		local cmp = require("cmp")
		local luasnip = require("luasnip")
		cmp.register_source("help_assets", require("config.core.helpassets").new())
		cmp.register_source("help_tags", require("config.core.helptags").new())

		cmp.setup({
			completion = {
				autocomplete = false,
			},
			snippet = {
				expand = function(args)
					luasnip.lsp_expand(args.body) -- For `luasnip` users.
				end,
			},
			view = { docs = { auto_open = false } },
			window = {
				completion = {
					scrollbar = false,
					winhighlight = "Normal:CmpNormal",
				},
			},
			mapping = cmp.mapping.preset.insert({
				["<C-b>"] = cmp.mapping.scroll_docs(-4),
				["<C-f>"] = cmp.mapping.scroll_docs(4),
				["<C-Space>"] = cmp.mapping.complete(),
				["<C-e>"] = cmp.mapping.abort(),
				["<Tab>"] = cmp.mapping(function(fallback)
					if cmp.visible() then
						cmp.confirm({ select = true })
					elseif luasnip.expandable() then
						luasnip.expand()
					elseif has_words_before() then
						cmp.complete()
						if #cmp.get_entries() == 1 then
							cmp.confirm({ select = true })
						end
					else
						fallback()
					end
				end, { "i", "s" }),
				["<S-Tab>"] = cmp.mapping(function(fallback)
					if cmp.visible() then
						cmp.select_prev_item()
					else
						fallback()
					end
				end, { "i", "s" }),
			}),

			formatting = {
				format = require("lspkind").cmp_format({
					kind = "icon",
					maxwidth = 20,
					ellipsis_char = "...",

					before = function(_, vim_item)
						vim_item.menu = ({ nvim_lsp = "" })["clangd"]
						return vim_item
					end,
				}),
				fields = {
					"icon",
					"abbr",
					"menu",
				},
			},
			sources = cmp.config.sources({
				{ name = "help_assets" },
				{ name = "help_tags" },
				{ name = "nvim_lsp" },
				{ name = "luasnip" }, -- For luasnip users.
				{ name = "path" },
				-- { name = "buffer" },
			}),
		})
		require("lspsaga").setup({
			ui = {
				border = "single",
				code_action = "󰉁",
			},

			beacon = { enable = false },
			definition = {
				width = 0.8,
				height = 0.5,
				number = false,
				list = false,
				cursorline = false,
				keys = {
					quit = "q",
				},
			},
			lightbulb = {
				virtual_text = false,
			},
			symbol_in_winbar = {
				enable = false,
			},
		})
		-- Set up lspconfig.
		local capabilities = require("cmp_nvim_lsp").default_capabilities()
		local servers = {
			"mesonlsp",
			"glsl_analyzer",
			"svelte",
			"ts_ls",
			"lua_ls",
			"ansiblels",
			"html",
			"cssls",
			"pyright",
			"bashls",
			"emmet_ls",
		}

		-- gopls asks go for the module cache, so it cannot start without go.
		if vim.fn.executable("go") == 1 then
			table.insert(servers, "gopls")
		end

		for _, server in ipairs(servers) do
			require("lspconfig")[server].setup({
				capabilities = capabilities,
				-- on_attach = function(client, bufnr)
				--   if client.server_capabilities.inlayHintProvider then
				--     vim.lsp.inlay_hint.enable(true)
				--   end
				-- end,
			})
		end

		-- Without rustup, the rust-analyzer that Mason installs runs instead.
		local rust_analyzer_cmd = { "rustup", "run", "stable", "rust-analyzer" }
		if vim.fn.executable("rustup") == 0 then
			rust_analyzer_cmd = { "rust-analyzer" }
		end

		require("lspconfig")["rust_analyzer"].setup({
			capabilities = capabilities,
			cmd = rust_analyzer_cmd,
		})

		vim.lsp.config("neocmake", {})
		vim.lsp.enable("neocmake")

		-- On Windows, clangd assumes the MSVC target and headers unless it may ask
		-- the compiler that compile_commands.json names, such as MSYS2's clang.
		local clangd_cmd = { "clangd", "-j=1" }
		if vim.fn.has("win32") == 1 then
			local drivers = {}
			for _, compiler in ipairs({ "clang", "gcc", "cc" }) do
				local path = vim.fn.exepath(compiler)
				local driver = vim.fs.normalize(vim.fs.dirname(path)) .. "/*"
				if path ~= "" and not vim.list_contains(drivers, driver) then
					table.insert(drivers, driver)
				end
			end

			if #drivers > 0 then
				table.insert(clangd_cmd, "--query-driver=" .. table.concat(drivers, ","))
			end
		end

		require("lspconfig")["clangd"].setup({
			capabilities = capabilities,
			cmd = clangd_cmd,
		})

		require("lspconfig")["lua_ls"].setup({
			capabilities = capabilities,
			settings = {
				Lua = {
					diagnostics = {
						globals = { "vim" },
					},
					workspace = {
						library = {
							[vim.fn.expand("$VIMRUNTIME/lua")] = true,
							[vim.fn.stdpath("config") .. "/lua"] = true,
						},
					},
				},
			},
		})
	end,
}
