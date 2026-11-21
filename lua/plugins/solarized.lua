local catppuccin_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "catppuccin")

-- Solarized Dark, monochrome-code variant.
-- Code tokens are one grey; meaning is carried by italic / bold / dim instead of hue.
-- Colour is reserved for signals that aren't in the buffer text: diagnostics, git, markdown.
local mono = "#839496" -- base0  - all code
local str = "#93a1a1" -- base1  - strings (bold)
local dim = "#586e75" -- base01 - comments (italic)

local base00 = "#657b83"
local base02 = "#073642"
local base03 = "#002b36"


-- stylua: ignore
local sol = {
	yellow  = "#a88c26",
	orange  = "#cb4b16",
	red     = "#dc322f",
	magenta = "#d33682",
	violet  = "#6c71c4",
	blue    = "#268bd2",
	cyan    = "#2aa198",
	green   = "#859900",
}

-- Code token colours, from the Solarized Monochrome Dark theme in VS Code.
-- stylua: ignore
local code = {
	text      = mono,
	operator  = mono,
	bracket   = mono,
	string    = str,
	comment   = dim,
	keyword   = mono,
	func      = mono,
	type      = sol.yellow,
	constant  = sol.blue,
	field     = mono,
	parameter = mono,
}

-- Editor chrome: line numbers, selections, borders and the neogit diff.
-- stylua: ignore
local ui = {
	line_number         = "#566c74",
	line_number_current = "#6e8a93",
	cursor_line         = base02,
	selection           = "#004454",
	search              = "#005a6f",
	match               = "#004454",
	tab                 = "#003847",
	border              = "#2c3036",
	float_border        = "#51676d",
	panel               = "#00212b",
	indent              = "#3d555c",
	-- Solarized green and red over the terminal's #00212b, at 15% for a line and 30% inline.
	diff_add            = "#143325",
	diff_add_inline     = "#28451e",
	diff_delete         = "#21242c",
	diff_delete_inline  = "#42262c",
}

-- Markdown colours, the values the 2026 Dark theme in VS Code gives the markdown scopes. Headings
-- keep the Solarized blue, which is calmer than the theme's light blue.
-- stylua: ignore
local markup = {
	heading     = sol.blue,
	emphasis    = "#c9d1d9",
	inline_code = "#79c0ff",
	link        = "#a5d6ff",
	quote       = "#7ee787",
	rule        = "#79c0ff",
}

-- Solarized ANSI set for :terminal. Note the bright slots are base tones, not brighter hues --
-- that's canonical Solarized. If tools that use bright colours (ls, fd, test runners) end up
-- looking washed out, swap in the hues in the comments and the greys go back to being hues.
-- stylua: ignore
local term = {
	[0]  = base02,      -- black
	[1]  = sol.red,     -- red
	[2]  = sol.green,   -- green
	[3]  = sol.yellow,  -- yellow
	[4]  = sol.blue,    -- blue
	[5]  = sol.magenta, -- magenta
	[6]  = sol.cyan,    -- cyan
	[7]  = mono,        -- white
	[8]  = dim,         -- bright black
	[9]  = sol.orange,  -- bright red
	[10] = sol.green,   -- bright green, or "#93d900"
	[11] = base00,      -- bright yellow, or "#e0a800"
	[12] = mono,        -- bright blue, or "#4aa3e0"
	[13] = sol.violet,  -- bright magenta
	[14] = str,         -- bright cyan
	[15] = mono,        -- bright white, or "#fdf6e3"
}

return {
	dir = catppuccin_dir,
	name = "catppuccin",
	commit = "8bd63e28af1791d85db2f2e22b3ce9537ad22830",
	priority = 100,
	config = function()
		require("catppuccin").setup({
			flavour = "mocha",
			background = {
				light = "latte",
				dark = "mocha",
			},
			transparent_background = true,
			show_end_of_buffer = false,
			-- terminal_color_* is set explicitly below instead, so the ANSI set
			-- matches the Solarized palette rather than catppuccin's.
			term_colors = false,
			dim_inactive = {
				enabled = false,
				shade = "dark",
				percentage = 0.15,
			},
			no_italic = false,
			no_bold = false,
			no_underline = false,
			-- Left empty on purpose: every style that matters is stated
			-- explicitly in highlight_overrides, so nothing is implicit.
			styles = {
				comments = {},
				conditionals = {},
				loops = {},
				functions = {},
				keywords = {},
				strings = {},
				variables = {},
				numbers = {},
				booleans = {},
				properties = {},
				types = {},
				operators = {},
				misc = {},
			},
			color_overrides = {
				all = {},
				mocha = {
					-- Accents, kept only for UI signals (diagnostics, git, markdown).
					rosewater = str,
					flamingo = str,
					pink = sol.magenta,
					mauve = sol.violet,
					red = sol.red,
					maroon = sol.orange,
					peach = sol.orange,
					yellow = sol.yellow,
					green = sol.green,
					teal = sol.cyan,
					sky = sol.cyan,
					sapphire = sol.blue,
					blue = sol.blue,
					lavender = sol.violet,
					-- Greys: Solarized base ramp.
					text = mono,
					subtext1 = str,
					subtext0 = mono,
					overlay2 = dim,
					overlay1 = dim,
					overlay0 = "#566c74",
					surface2 = "#14505f",
					surface1 = "#004454",
					surface0 = base02,
					base = base03,
					mantle = "#00212b",
					crust = "#011b23",
				},
				frappe = {},
				macchiato = {},
				latte = {},
			},
			highlight_overrides = {
				mocha = function(mocha)
					local o = {}

					-- Every highlight group below sits in a pool, and every pool has
					-- one entry in the look table further down. To give a kind of
					-- token bold, italic or a weight of its own, edit that one line
					-- rather than hunting for the group. Treesitter captures and the
					-- LSP semantic tokens that mean the same thing share a pool, so
					-- one edit covers both.
					local pool = {}

					-- --- code ----------------------------------------------------
					pool.keywords = {
						"Statement",
						"Keyword",
						"Conditional",
						"Repeat",
						"Exception",
						"@keyword",
						"@keyword.function",
						"@keyword.operator",
						"@keyword.return",
						"@keyword.conditional",
						"@keyword.conditional.ternary",
						"@keyword.repeat",
						"@keyword.exception",
						"@keyword.import",
						"@keyword.debug",
						"@keyword.type",
						"@keyword.type.c",
						"@keyword.type.cpp",
						"@lsp.type.keyword",
					}

					-- Storage and qualifier keywords: static, const, async.
					pool.modifiers = {
						"StorageClass",
						"@keyword.modifier",
						"@keyword.coroutine",
						"@tag.attribute",
						"@lsp.type.modifier",
					}

					pool.functions = {
						"Function",
						"@function",
						"@function.call",
						"@function.method",
						"@function.method.call",
						"@constructor",
						"@lsp.type.function",
						"@lsp.type.method",
						"@lsp.typemod.function.declaration",
						"@lsp.typemod.function.definition",
						"@lsp.typemod.function.static",
						"@lsp.typemod.method.declaration",
						"@lsp.typemod.method.definition",
						"@lsp.typemod.method.static",
						"@lsp.typemod.method.abstract",
						"@lsp.typemod.method.constructorOrDestructor",
						"@function.macro",
						"MacroCall",
					}

					pool.builtin_functions = {
						"@function.builtin",
						"@function.builtin.bash",
						"@lsp.typemod.function.defaultLibrary",
						"@lsp.typemod.method.defaultLibrary",
					}

					pool.macros = {
						"Macro",
						"@lsp.type.macro",
					}

					pool.variables = {
						"Identifier",
						"@variable",
						"@lsp.type.variable",
					}

					-- The language's own names: self, this, nil, __func__.
					pool.builtin_variables = {
						"@variable.builtin",
						"@lsp.type.selfKeyword",
					}

					-- Where a name lives and whether it can be written to.
					pool.variable_scopes = {
						"@lsp.typemod.variable.readonly",
						"@lsp.typemod.variable.static",
						"@lsp.typemod.variable.fileScope",
						"@lsp.typemod.variable.globalScope",
						"@lsp.typemod.variable.classScope",
						"@lsp.typemod.variable.functionScope",
					}

					pool.parameters = {
						"@variable.parameter",
						"@lsp.type.parameter",
						"@lsp.type.constParameter",
						"@lsp.typemod.parameter.declaration",
						"@lsp.typemod.parameter.definition",
						"@lsp.typemod.parameter.readonly",
					}

					pool.builtin_parameters = {
						"@variable.parameter.builtin",
					}

					-- An argument the callee can write through, so the caller sees
					-- the change. Give this pool underline to spot them at a glance.
					pool.mutable_arguments = {
						"@lsp.typemod.variable.usedAsMutableReference",
						"@lsp.typemod.variable.usedAsMutablePointer",
						"@lsp.typemod.parameter.usedAsMutableReference",
						"@lsp.typemod.parameter.usedAsMutablePointer",
					}

					-- Struct and object members.
					pool.members = {
						"@variable.member",
						"@property",
						"@field",
						"@lsp.type.property",
						"@lsp.type.field",
						"@lsp.type.event",
					}

					-- A field where the struct declares it, as opposed to where it is used.
					pool.member_declarations = {
						"@lsp.typemod.property.declaration",
						"@lsp.typemod.field.declaration",
					}

					pool.attributes = {
						"@attribute",
						"@lsp.type.decorator",
						"@lsp.type.attribute",
						"@lsp.type.derive",
						"@lsp.type.deriveHelper",
					}

					pool.builtin_attributes = {
						"@attribute.builtin",
						"@lsp.type.builtinAttribute",
					}

					pool.constants = {
						"Constant",
						"@constant",
						"@constant.macro",
						"@lsp.type.enumMember",
						"@lsp.type.const",
					}

					pool.builtin_constants = {
						"@constant.builtin",
					}

					pool.numbers = {
						"Number",
						"Float",
						"@number",
						"@number.float",
						"@lsp.type.number",
					}

					pool.booleans = {
						"Boolean",
						"@boolean",
					}

					pool.characters = {
						"Character",
						"@character",
						"@character.special",
					}

					-- Types the user wrote, so `struct LineRenderer` reads as a
					-- slanted keyword followed by an upright name.
					pool.types = {
						"Type",
						"Structure",
						"Typedef",
						"@type",
						"@type.definition",
						"@type.qualifier",
						"@lsp.type.type",
						"@lsp.type.class",
						"@lsp.type.struct",
						"@lsp.type.enum",
						"@lsp.type.interface",
						"@lsp.type.union",
						"@lsp.type.typeParameter",
						"@lsp.type.typeAlias",
						"@lsp.type.concept",
						"@lsp.type.lifetime",
						"@lsp.type.generic",
					}

					-- Types the language provides: int, void, size_t.
					pool.builtin_types = {
						"@type.builtin",
						"@type.builtin.c",
						"@type.builtin.cpp",
						"@type.qualifier.c",
						"@type.qualifier.cpp",
						"@lsp.type.builtinType",
						"@lsp.type.selfTypeKeyword",
					}

					-- Names that came from the standard library, kept upright so a
					-- std:: call does not slant the way a builtin type does.
					pool.library_names = {
						"@lsp.typemod.variable.defaultLibrary",
						"@lsp.typemod.class.defaultLibrary",
						"@lsp.typemod.type.defaultLibrary",
						"@lsp.typemod.enum.defaultLibrary",
						"@lsp.typemod.enumMember.defaultLibrary",
						"@lsp.typemod.typeAlias.defaultLibrary",
						"@lsp.typemod.namespace.defaultLibrary",
					}

					-- A name the server could not resolve, and an escape that is
					-- not valid. Add "undercurl" here to see them marked up.
					pool.errors = {
						"@lsp.type.unresolvedReference",
						"@lsp.type.invalidEscapeSequence",
					}

					-- A type the compiler worked out rather than one that was
					-- written down: auto, decltype, and a dependent name.
					pool.deduced_types = {
						"@lsp.typemod.type.deduced",
						"@lsp.typemod.class.deduced",
						"@lsp.typemod.type.dependentName",
						"@lsp.typemod.class.dependentName",
					}

					-- A binding that can be written to, and code that suspends or
					-- leaves the current function.
					pool.mutable_bindings = {
						"@lsp.typemod.variable.mutable",
						"@lsp.typemod.selfKeyword.mutable",
					}

					pool.async_names = {
						"@lsp.typemod.function.async",
						"@lsp.typemod.method.async",
						"@lsp.typemod.keyword.async",
					}

					pool.control_flow = {
						"@lsp.typemod.keyword.controlFlow",
					}

					-- Rust marks these unsafe. Bold or underline is worth spending
					-- here even in a monochrome buffer.
					pool.unsafe_code = {
						"@lsp.typemod.function.unsafe",
						"@lsp.typemod.method.unsafe",
						"@lsp.typemod.operator.unsafe",
						"@lsp.typemod.keyword.unsafe",
					}

					-- Anything the server marked as no longer to be used. Add
					-- "strikethrough" here to see it struck out in the buffer.
					pool.deprecated = {
						"@lsp.typemod.variable.deprecated",
						"@lsp.typemod.function.deprecated",
						"@lsp.typemod.method.deprecated",
						"@lsp.typemod.property.deprecated",
						"@lsp.typemod.class.deprecated",
						"@lsp.typemod.type.deprecated",
						"@lsp.typemod.enumMember.deprecated",
					}

					pool.operators = {
						"Operator",
						"@operator",
						"@lsp.type.operator",
						"@lsp.type.arithmetic",
						"@lsp.type.bitwise",
						"@lsp.type.comparison",
						"@lsp.type.logical",
						"@lsp.type.macroBang",
						"@lsp.typemod.operator.userDefined",
					}

					-- () {} []
					pool.brackets = {
						"@punctuation.bracket",
						"@lsp.type.attributeBracket",
						"@lsp.type.bracket",
						"@lsp.type.brace",
						"@lsp.type.parenthesis",
						"@lsp.type.angle",
					}

					-- , ; :
					pool.punctuation = {
						"Delimiter",
						"@punctuation.delimiter",
						"@punctuation.special",
						"@tag.delimiter",
						"@lsp.type.punctuation",
						"@lsp.type.colon",
						"@lsp.type.comma",
						"@lsp.type.dot",
						"@lsp.type.semicolon",
					}

					pool.preprocessor = {
						"@keyword.directive",
						"@keyword.directive.define",
						"@keyword.import.c",
						"@keyword.import.cpp",
						"PreProc",
						"Include",
						"Define",
						"PreCondit",
					}

					pool.modules = {
						"@module",
						"@lsp.type.namespace",
						"@lsp.type.toolModule",
					}

					pool.builtin_modules = {
						"@module.builtin",
					}

					pool.labels = {
						"Label",
						"@label",
						"@lsp.type.label",
					}

					pool.tags = {
						"Tag",
						"@tag",
						"@tag.builtin",
					}

					pool.specials = {
						"Special",
						"SpecialChar",
						"Debug",
						"@string.special",
						"@string.special.symbol",
						"@string.special.path",
					}

					-- What the server could not name. Seeing these means the
					-- semantic token map above has a gap.
					pool.unknown = {
						"@lsp.type.unknown",
					}

					-- --- comments and strings ------------------------------------
					pool.comments = {
						"Comment",
						"SpecialComment",
						"@comment",
						"@lsp.type.comment",
					}

					pool.comment_docs = {
						"@comment.documentation",
					}

					-- TODO, FIXME, NOTE and the rest. Bold lifts them out of the
					-- comment they sit in without spending a colour on them.
					pool.comment_notes = {
						"Todo",
						"@comment.todo",
						"@comment.note",
						"@comment.warning",
						"@comment.error",
					}

					-- @brief, @param and the other doxygen tags.
					pool.comment_tags = {
						"@keyword.doxygen",
					}

					pool.strings = {
						"String",
						"@string",
						"@string.regexp",
						"@string.documentation",
						"@lsp.type.string",
						"@lsp.type.regexp",
					}

					pool.string_escapes = {
						"@string.escape",
						"@lsp.type.escapeSequence",
						"@lsp.type.formatSpecifier",
					}

					pool.string_urls = {
						"@string.special.url",
					}

					-- --- markup: colour lives here, headings are navigation ------
					pool.markup_headings = {
						"@markup.heading.markdown",
						"@markup.heading.1.markdown",
						"@markup.heading.2.markdown",
						"@markup.heading.3.markdown",
						"@markup.heading.4.markdown",
						"@markup.heading.5.markdown",
						"@markup.heading.6.markdown",
						"@markup.heading.1.vimdoc",
						"@markup.heading.2.vimdoc",
						"@markup.heading.3.vimdoc",
						"@markup.heading.4.vimdoc",
						"RenderMarkdownH1",
						"RenderMarkdownH2",
						"RenderMarkdownH3",
						"RenderMarkdownH4",
						"RenderMarkdownH5",
						"RenderMarkdownH6",
					}

					pool.markup_heading_lines = {
						"RenderMarkdownH1Bg",
						"RenderMarkdownH2Bg",
						"RenderMarkdownH3Bg",
						"RenderMarkdownH4Bg",
						"RenderMarkdownH5Bg",
						"RenderMarkdownH6Bg",
					}

					pool.markup_links = {
						"@markup.link.label",
					}

					-- In a help file, the *tag* a link jumps to.
					pool.markup_link_labels = {
						"@markup.link.label.markdown",
						"@markup.link.label.markdown_inline",
						"RenderMarkdownLink",
						"@label.vimdoc",
					}

					pool.help_links = {
						"@markup.link.vimdoc",
					}

					-- The whole link, brackets included. The label and the address inside it take
					-- their own colour over this one.
					pool.markdown_links = {
						"@markup.link.markdown_inline",
					}

					pool.markup_link_urls = {
						"@markup.link.url.markdown",
						"@markup.link.url.markdown_inline",
						"@string.special.url.vimdoc",
					}

					pool.markdown_italic = {
						"@markup.italic.markdown_inline",
					}

					pool.markdown_strong = {
						"@markup.strong.markdown_inline",
					}

					pool.markdown_strikethrough = {
						"@markup.strikethrough.markdown_inline",
					}

					pool.markup_inline_code = {
						"@markup.raw.markdown_inline",
					}

					-- C comments are parsed as vimdoc, so this colours `names` there too.
					pool.help_inline_code = {
						"@markup.raw.vimdoc",
					}

					-- A fenced block with a language takes that language's colours over this one.
					pool.markup_code_blocks = {
						"@markup.raw.block.markdown",
						"@markup.raw.block.vimdoc",
					}

					pool.markdown_quotes = {
						"@markup.quote.markdown",
						"RenderMarkdownQuote",
					}

					pool.markdown_rules = {
						"RenderMarkdownDash",
					}

					pool.markup_code = {
						"RenderMarkdownCode",
					}

					-- The fallbacks for a language with no markup group of its own.
					pool.markup_raw = {
						"@markup.raw",
					}

					pool.markup_raw_block = {
						"@markup.raw.block",
					}

					pool.markup_italic = {
						"@markup.italic",
					}

					pool.markup_strong = {
						"@markup.strong",
					}

					pool.markup_link = {
						"@markup.link",
					}

					pool.string_underlined = {
						"@string.underlined",
					}

					pool.tasklist_green = {
						"@tasklist.green",
					}

					pool.tasklist_yellow = {
						"@tasklist.yellow",
					}

					pool.tasklist_red = {
						"@tasklist.red",
					}

					-- One line per pool, and this is the line to edit. style takes
					-- any of "bold", "italic", "underline", "undercurl",
					-- "strikethrough" and "reverse"; an empty table is upright text
					-- at normal weight. The builtin pools that sit flat here are one
					-- word away from slanting, the way builtin_types already does.
					-- stylua: ignore
					local look = {
						keywords               = { fg = code.keyword,                    style = {} },
						modifiers              = { fg = code.keyword,                    style = { "italic" } },
						functions              = { fg = code.func,                       style = {} },
						builtin_functions      = { fg = code.func,                       style = {} },
						macros                 = { fg = code.constant,                   style = {} },
						variables              = { fg = code.text,                       style = {} },
						builtin_variables      = { fg = code.text,                       style = { "italic" } },
						variable_scopes        = {                                       style = {} },
						parameters             = { fg = code.parameter,                  style = {} },
						builtin_parameters     = { fg = code.parameter,                  style = {} },
						mutable_arguments      = {                                       style = {} },
						members                = { fg = code.field,                      style = {} },
						member_declarations    = { fg = code.text,                       style = {} },
						attributes             = { fg = code.text,                       style = {} },
						builtin_attributes     = { fg = code.text,                       style = {} },
						constants              = { fg = code.constant,                   style = { "bold" } },
						builtin_constants      = { fg = code.constant,                   style = { "bold" } },
						numbers                = { fg = code.constant,                   style = {} },
						booleans               = { fg = code.constant,                   style = {} },
						characters             = { fg = code.string,                     style = { "bold" } },
						types                  = { fg = code.type,                       style = {} },
						builtin_types          = { fg = code.type,                       style = { "italic" } },
						library_names          = {                                       style = {} },
						deprecated             = {                                       style = {} },
						errors                 = { fg = code.text,                       style = {} },
						deduced_types          = { fg = code.type,                       style = { "italic" } },
						mutable_bindings       = {                                       style = {} },
						async_names            = {                                       style = {} },
						control_flow           = {                                       style = {} },
						unsafe_code            = {                                       style = {} },
						operators              = { fg = code.operator,                   style = {} },
						brackets               = { fg = code.bracket,                    style = {} },
						punctuation            = { fg = code.operator,                   style = {} },
						preprocessor           = { fg = sol.green,                       style = {"bold"} },
						modules                = { fg = code.text,                       style = {} },
						builtin_modules        = { fg = code.text,                       style = {} },
						labels                 = { fg = code.string,                     style = { "bold" } },
						tags                   = { fg = code.text,                       style = {} },
						specials               = { fg = code.text,                       style = {} },
						unknown                = { fg = code.text,                       style = {} },
						comments               = { fg = code.comment,                    style = { "italic" } },
						comment_docs           = { fg = code.comment,                    style = { "italic" } },
						comment_notes          = { fg = code.comment,                    style = { "bold", "italic" } },
						comment_tags           = { fg = sol.green,                       style = { "italic" } },
						strings                = { fg = code.string,                     style = { "bold" } },
						string_escapes         = { fg = code.string,                     style = { "bold" } },
						string_urls            = { fg = sol.blue,                        style = { "underline" } },
						markup_headings        = { fg = markup.heading,                  style = { "bold" } },
						markup_heading_lines   = { fg = markup.heading,     bg = "NONE", style = { "bold" } },
						markup_links           = { fg = sol.blue,                        style = { "bold", "underline" } },
						markup_link_labels     = { fg = markup.link,                     style = {} },
						markdown_links         = { fg = code.text,                       style = {} },
						help_links             = { fg = markup.link,                     style = { "underline" } },
						markup_link_urls       = { fg = code.text,                       style = { "underline" } },
						markdown_italic        = { fg = markup.emphasis,                 style = { "italic" } },
						markdown_strong        = { fg = markup.emphasis,                 style = { "bold" } },
						markdown_strikethrough = { fg = code.text,                       style = { "strikethrough" } },
						markup_inline_code     = { fg = markup.inline_code,              style = {} },
						help_inline_code       = { fg = str,                             style = {} },
						markup_code_blocks     = { fg = code.text,                       style = {} },
						markdown_quotes        = { fg = markup.quote,                    style = {} },
						markdown_rules         = { fg = markup.rule,                     style = { "bold" } },
						markup_code            = {                          bg = base02 },
						markup_raw             = { fg = sol.green,                       style = {} },
						markup_raw_block       = { fg = str,                             style = {} },
						markup_italic          = { fg = "NONE",                          style = { "italic" } },
						markup_strong          = { fg = str,                             style = { "bold" } },
						markup_link            = { fg = sol.blue,                        style = { "underline" } },
						string_underlined      = {                                       style = { "underline" } },
						tasklist_green         = { fg = sol.green,                       style = {} },
						tasklist_yellow        = { fg = sol.yellow,                      style = {} },
						tasklist_red           = { fg = sol.orange,                      style = {} },
					}

					for name, groups in pairs(pool) do
						local spec = look[name]
						for _, group in ipairs(groups) do
							o[group] = { fg = spec.fg, bg = spec.bg, style = spec.style }
						end
					end

					-- ibl copies these on ColorScheme, before the highlights table further down is
					-- applied, so they are set here. The indent is lighter than the theme's #93a1a180.
					o.Whitespace = { fg = base02 }
					o.NonText = { fg = base02 }
					o.IblIndent = { fg = ui.indent }
					o.IblScope = { fg = ui.indent }
					o.MiniIndentscopeSymbol = { fg = ui.indent }

					return o
				end,
			},
			integrations = {
				cmp = true,
				gitsigns = true,
				nvimtree = true,
				treesitter = true,
				notify = false,
				mini = {
					enabled = true,
					indentscope_color = "",
				},
			},
		})

		vim.cmd.colorscheme("catppuccin")

		local augroup = vim.api.nvim_create_augroup("Solarized", { clear = true })

		-- clangd tags every macro the same way. A macro name followed straight by "(" takes
		-- arguments, so it is painted as a function.
		vim.api.nvim_create_autocmd("LspTokenUpdate", {
			group = augroup,
			callback = function(args)
				local token = args.data.token
				if token.type ~= "macro" then
					return
				end
				local line = vim.api.nvim_buf_get_lines(args.buf, token.line, token.line + 1, false)[1]
				if line and line:sub(token.end_col + 1, token.end_col + 1) == "(" then
					vim.lsp.semantic_tokens.highlight_token(token, args.buf, args.data.client_id, "MacroCall")
				end
			end,
		})

		-- clangd sends code the preprocessor skips as one comment token per line. A terminal has no
		-- opacity, so each colour inside it is mixed halfway toward the background instead.
		local function blend(foreground, background, alpha)
			local out = "#"
			for _, i in ipairs({ 2, 4, 6 }) do
				local f = tonumber(foreground:sub(i, i + 1), 16)
				local b = tonumber(background:sub(i, i + 1), 16)
				out = out .. string.format("%02x", math.floor(f * alpha + b * (1 - alpha) + 0.5))
			end
			return out
		end

		local inactive_groups = {}
		vim.api.nvim_create_autocmd("ColorScheme", {
			group = augroup,
			callback = function()
				inactive_groups = {}
			end,
		})

		-- A capture such as keyword.conditional falls back to @keyword when the more specific
		-- group is not defined, the same way the treesitter highlighter resolves it.
		local function inactive_group(capture, lang)
			local key = capture .. "." .. lang
			if inactive_groups[key] ~= nil then
				return inactive_groups[key]
			end
			local name = capture == "Normal" and "Normal" or "@" .. key
			local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
			while not hl.fg and name ~= "Normal" do
				name = name:match("^(.+)%.[^.]+$")
				if not name then
					-- Captures such as spell carry no colour and leave the one under them alone.
					inactive_groups[key] = false
					return false
				end
				hl = vim.api.nvim_get_hl(0, { name = name, link = false })
			end
			local foreground = hl.fg and string.format("#%06x", hl.fg) or mono
			local group = "Inactive_" .. key:gsub("[^%w]", "_")
			vim.api.nvim_set_hl(0, group, {
				fg = blend(foreground, base03, 0.5),
				italic = hl.italic,
				bold = hl.bold,
			})
			inactive_groups[key] = group
			return group
		end

		vim.api.nvim_create_autocmd("LspTokenUpdate", {
			group = augroup,
			callback = function(args)
				local token = args.data.token
				local client = vim.lsp.get_client_by_id(args.data.client_id)
				if token.type ~= "comment" or not client or client.name ~= "clangd" then
					return
				end
				local id = args.data.client_id
				local st = vim.lsp.semantic_tokens
				st.highlight_token(token, args.buf, id, inactive_group("Normal", "c"), { priority = 127 })

				local parser = vim.treesitter.get_parser(args.buf, nil, { error = false })
				if not parser then
					return
				end

				local trees = parser:parse({ token.line, token.line + 1 })
				local tree = trees and trees[1]
				local query = vim.treesitter.query.get(parser:lang(), "highlights")
				if not tree or not query then
					return
				end

				for capture_id, node in query:iter_captures(tree:root(), args.buf, token.line, token.line + 1) do
					local start_row, start_col, end_row, end_col = node:range()
					local first = start_row < token.line and token.start_col or math.max(start_col, token.start_col)
					local last = end_row > token.line and token.end_col or math.min(end_col, token.end_col)
					local group = inactive_group(query.captures[capture_id], parser:lang())
					if group and first < last then
						local piece = vim.tbl_extend("force", token, { start_col = first, end_col = last })
						st.highlight_token(piece, args.buf, id, group, { priority = 128 })
					end
				end
			end,
		})

		for i = 0, 15 do
			vim.g["terminal_color_" .. i] = term[i]
		end

		-- Each line here works like :highlight: the colours it names replace the ones the group has,
		-- and a style list replaces all its styles. "NONE" clears a colour.
		-- stylua: ignore
		local highlights = {
			-- chrome
			LineNr                     = { fg = ui.line_number },
			LineNrAbove                = { fg = ui.line_number },
			LineNrBelow                = { fg = ui.line_number },
			CursorLine                 = {                              bg = ui.cursor_line },
			CursorLineNr               = { fg = ui.line_number_current, bg = ui.cursor_line,        style = {} },
			CursorLineSign             = { link = "CursorLine" },

			-- CursorLine and Visual were the same colour in the VS Code theme, which made selections
			-- invisible on the current line. Split here.
			Visual                     = { fg = "NONE",                 bg = ui.selection,          style = {} },

			Search                     = { fg = str,                    bg = ui.search },
			IncSearch                  = { fg = base03,                 bg = sol.yellow,            style = { "bold" } },
			CurSearch                  = { fg = base03,                 bg = sol.orange,            style = { "bold" } },

			-- Brackets are the same grey as everything else now, so the match needs a cue of its own.
			-- Swap the bg for style = { "underline" } if this is too loud.
			MatchParen                 = { fg = str,                    bg = ui.match,              style = { "bold" } },

			TabLineSel                 = { fg = str,                    bg = ui.tab,                style = {} },
			TabLineFill                = {                              bg = base03 },
			TabLine                    = { fg = base00,                 bg = base03 },

			QuickFixLine               = {                              bg = base02,                style = { "bold" } },

			WinSeparator              = { fg = base02,                 bg = "NONE" },
			EndOfBuffer                = { fg = ui.border },

			-- floats stay transparent
			NormalFloat                = {                              bg = "NONE" },
			FloatFooter                = {                              bg = "NONE" },
			FloatTitle                 = {                              bg = "NONE" },
			FloatBorder                = { fg = ui.float_border,        bg = "NONE" },
			TelescopeSelection         = {                              bg = "NONE",                style = { "bold" } },
			TelescopeSelectionCaret    = { fg = sol.cyan,               bg = "NONE" },
			TelescopeMatching          = { fg = sol.yellow,                                         style = { "bold" } },
			TelescopeBorder            = { fg = ui.float_border,        bg = "NONE" },
			TelescopePromptBorder      = { fg = ui.float_border,        bg = "NONE" },
			TelescopeResultsBorder     = { fg = ui.float_border,        bg = "NONE" },
			TelescopePreviewBorder     = { fg = ui.float_border,        bg = "NONE" },
			NvimTreeWinSeparator       = { fg = base02,                 bg = "NONE" },
			NvimTreeEndOfBuffer        = { fg = ui.border },
			RenderMarkdownCodeInline   = {                              bg = "NONE" },

			-- clangd sends code the preprocessor skips as a comment token, and only that.
			["@lsp.type.comment.c"]    = { link = "Normal" },
			["@lsp.type.comment.cpp"]  = { link = "Normal" },

			-- signals: colour lives here, not in the code
			DiagnosticError            = { fg = sol.red },
			DiagnosticWarn             = { fg = sol.yellow },
			DiagnosticInfo             = { fg = sol.blue },
			DiagnosticHint             = { fg = sol.cyan },
			DiagnosticOk               = { fg = sol.green },

			GitSignsAdd                = { fg = sol.green },
			GitSignsChange             = { fg = sol.yellow },
			GitSignsUntracked          = { fg = code.parameter },
			GitSignsDelete             = { fg = sol.red },
			GitSignsAddCul             = { fg = sol.green,              bg = base02 },
			GitSignsChangeCul          = { fg = sol.yellow,             bg = base02 },
			GitSignsDeleteCul          = { fg = sol.red,                bg = base02 },
			GitSignsChangedeleteCul    = { fg = sol.red,                bg = base02 },
			GitSignsTopdeleteCul       = { fg = sol.red,                bg = base02 },
			GitSignsUntrackedCul       = { fg = sol.green,              bg = base02 },

			DapBreakpointColor         = { fg = sol.red },
			DapBreakpointCondition     = { fg = sol.yellow },
			DapStopped                 = { fg = sol.green },

			CmpItemKindIcon            = { fg = sol.blue },

			-- neogit
			NeogitDiffContext          = {                              bg = "NONE" },
			NeogitDiffContextHighlight = {                              bg = "NONE" },
			NeogitDiffAdd              = { fg = "NONE",                 bg = ui.diff_add },
			NeogitDiffAddHighlight     = { fg = "NONE",                 bg = ui.diff_add },
			NeogitDiffAddInline        = {                              bg = ui.diff_add_inline },
			NeogitDiffDelete           = { fg = "NONE",                 bg = ui.diff_delete },
			NeogitDiffDeleteHighlight  = { fg = "NONE",                 bg = ui.diff_delete },
			NeogitDiffDeleteInline     = {                              bg = ui.diff_delete_inline },
			NeogitDiffHeader           = { fg = code.text,              bg = ui.panel,              style = { "bold" } },
			NeogitDiffHeaderHighlight  = { fg = code.text,              bg = ui.panel,              style = { "bold" } },
			NeogitHunkHeader           = { fg = code.operator,          bg = ui.cursor_line,        style = {} },
			NeogitHunkHeaderHighlight  = { fg = code.text,              bg = ui.tab,                style = {} },
			NeogitHunkHeaderCursor     = { fg = code.text,              bg = ui.tab,                style = {} },
			NeogitSectionHeader        = { fg = code.text,                                          style = { "bold" } },
			NeogitBranch               = { fg = code.parameter,                                     style = { "bold" } },
			NeogitBranchHead           = { fg = code.parameter,                                     style = { "bold", "underline" } },
			NeogitRemote               = { fg = code.field,                                         style = { "bold" } },
			NeogitGraphAuthor          = { fg = code.operator },
			NeogitCursorLine           = {                              bg = ui.cursor_line },
			NeogitFloatBorder          = { fg = ui.float_border,        bg = "NONE" },
			NeogitActiveItem           = { fg = "NONE",                 bg = "NONE" },
			NeogitDiffContextCursor    = {                              bg = "NONE" },
			NeogitDiffAddCursor        = { fg = "NONE",                 bg = ui.diff_add },
			NeogitDiffDeleteCursor     = { fg = "NONE",                 bg = ui.diff_delete },
			NeogitCommitViewHeader     = { fg = code.parameter,         bg = "NONE",                style = { "bold" } },
			NeogitCommitViewName       = { fg = code.field,                                         style = { "bold" } },
			NeogitCommitViewEmail      = { fg = code.string,                                        style = {} },
			NeogitCommitViewTitle      = { fg = code.func,                                          style = { "bold" } },
			NeogitCommitViewDate       = { fg = code.comment,                                       style = { "bold" } },
			NeogitCommitViewSignature  = { fg = sol.green },
		}

		local styles = { "bold", "italic", "underline", "undercurl", "strikethrough", "reverse" }

		for group, spec in pairs(highlights) do
			-- :highlight drops a link and starts the group from nothing, and so does this.
			---@type table<string, any>
			local hl = vim.api.nvim_get_hl(0, { name = group })
			if spec.link or hl.link then
				hl = { link = spec.link }
			end

			hl.cterm = hl.cterm or {}
			if spec.style then
				for _, style in ipairs(styles) do
					hl[style] = nil
				end
				for _, style in ipairs(spec.style) do
					hl[style] = true
				end
			end

			hl.fg = spec.fg or hl.fg
			hl.bg = spec.bg or hl.bg
			vim.api.nvim_set_hl(0, group, hl)
		end
	end,
}
