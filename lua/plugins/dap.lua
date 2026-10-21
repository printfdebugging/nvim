local nvim_dap_disasm_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-dap-disasm")
local nvim_dap_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-dap")
local nvim_dap_view_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-dap-view")
local nvim_dap_go_dir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "nvim-dap-go")

return {
   dir = nvim_dap_disasm_dir,
   dependencies = {
      { dir = nvim_dap_dir },
      { dir = nvim_dap_view_dir },
      { dir = nvim_dap_go_dir },
   },
   config = function()
      local dap = require("dap")
      local dapview = require("dap-view")
      local helpers = require("config.core.helpers")

      local setupDapConfig = function()
         dap.adapters.gdb = {
            type = "executable",
            command = "gdb",
            args = { "--interpreter=dap", "--eval-command", "set print pretty on" },
         }
         dap.configurations.c = {
            {
               name = "Launch",
               type = "gdb",
               request = "launch",
               program = function()
                  return helpers.getProgramPathForCwd()
               end,
               args = {}, -- provide arguments if needed
               cwd = "${workspaceFolder}",
               stopAtBeginningOfMainSubprogram = false,
            },
         }
         dap.configurations.cpp = {
            {
               name = "Launch",
               type = "gdb",
               request = "launch",
               program = function()
                  return helpers.getProgramPathForCwd()
               end,
               args = {}, -- provide arguments if needed
               cwd = "${workspaceFolder}",
               stopAtBeginningOfMainSubprogram = false,
            },
         }
      end

      local setupDapGoConfig = function()
         require("dap-go").setup({
            dap_configurations = {
               {
                  type = "go",
                  name = "Attach",
                  mode = "local",
                  request = "attach",
                  processId = function()
                     local program_name = helpers.getProgramPathForCwd()
                     return tonumber(vim.fn.system("pidof " .. program_name))
                  end,
               },
            },

            delve = {
               path = "dlv",
               initialize_timeout_sec = 22,
               port = "${port}",
               args = {},
               build_flags = {},
               detached = vim.fn.has("win32") == 0,
               cwd = nil,
            },

            tests = {
               verbose = false,
            },
         })
      end

      local setupDapSigns = function()
         vim.fn.sign_define("DapBreakpoint", { text = "", texthl = "DapBreakpointColor", linehl = "", numhl = "" })
         vim.fn.sign_define("DapStopped", { text = "", texthl = "DapBreakpointColor", linehl = "", numhl = "" })
         vim.fn.sign_define(
            "DapBreakpointCondition",
            { text = "", texthl = "DapBreakpointColor", linehl = "", numhl = "" }
         )
      end

      local setupDapListeners = function()
         dap.listeners.before.attach.dap_view = function()
            dapview.open()
         end
         dap.listeners.before.launch.dap_view = function()
            dapview.open()
         end
         dap.listeners.before.event_terminated.dap_view = function()
            dapview.close()
         end
         dap.listeners.before.event_exited.dap_view = function()
            dapview.close()
         end
      end

      local setupDapDisasm = function()
         require("dap-disasm").setup({
            dapview_register = true,
            dapview = {
               keymap = "d",
               label = "󰒓 [D]",
               short_label = "󰒓 [D]",
            },

            winbar = true,
            sign = "DapStopped",
            ins_before_memref = 20,
            ins_after_memref = 20,

            controls = {
               step_into = "Step Into",
               step_over = "Step Over",
               step_back = "Step Back",
            },

            -- Columns to display in the disassembly view
            columns = {
               "address",
               "instructionBytes",
               "instruction",
            },
         })
      end

      local setupDapViewConfig = function()
         dapview.setup({
            winbar = {
               show = true,
               sections = {
                  "breakpoints",
                  "scopes",
                  "watches",
                  "disassembly",
                  "exceptions",
                  "threads",
                  "repl",
                  "console",
               },
               default_section = "breakpoints",
               base_sections = {
                  breakpoints = {
                     keymap = "b",
                     label = " [B]",
                     short_label = " [B]",
                  },
                  scopes = {
                     keymap = "s",
                     label = "󰂥 [S]",
                     short_label = "󰂥 [S]",
                  },
                  exceptions = {
                     keymap = "e",
                     label = "󰢃 [E]",
                     short_label = "󰢃 [E]",
                  },
                  watches = {
                     keymap = "w",
                     label = "󰛐 [W]",
                     short_label = "󰛐 [W]",
                  },
                  threads = {
                     keymap = "t",
                     label = "󱉯 [T]",
                     short_label = "󱉯 [T]",
                  },
                  repl = {
                     keymap = "r",
                     label = "󰯃 [R]",
                     short_label = "󰯃 [R]",
                  },
                  sessions = {
                     keymap = "k", -- I ran out of mnemonics
                     label = " [K]",
                     short_label = " [K]",
                  },
                  console = {
                     keymap = "c",
                     label = "󰆍 [C]",
                     short_label = "󰆍 [C]",
                  },
               },
               -- Add your own sections
               custom_sections = {},
               controls = {
                  enabled = true,
                  position = "left",
                  buttons = {
                     "play",
                     "step_into",
                     "step_over",
                     "step_out",
                     "step_back",
                     "run_last",
                     "terminate",
                     "disconnect",
                  },
                  custom_buttons = {},
               },
            },
            windows = {
               size = 0.50,
               position = "right",
               terminal = {
                  size = 0.55,
                  position = "right",
                  hide = {},
               },
            },
            icons = {
               disabled = "",
               disconnect = "",
               enabled = "",
               filter = "󰈲",
               negate = " ",
               pause = "",
               play = "",
               run_last = "",
               step_back = "",
               step_into = "",
               step_out = "",
               step_over = "",
               terminate = "",
            },
            help = {
               border = nil,
            },
            render = {
               -- Optionally a function that takes two `dap.Variable`'s as arguments
               -- and is forwarded to a `table.sort` when rendering variables in the scopes view
               sort_variables = nil,
            },
            -- Controls how to jump when selecting a breakpoint or navigating the stack
            -- Comma separated list, like the built-in 'switchbuf'. See :help 'switchbuf'
            -- Only a subset of the options is available: newtab, useopen, usetab and uselast
            -- Can also be a function that takes the current winnr and the bufnr that will jumped to
            -- If a function, should return the winnr of the destination window
            switchbuf = "usetab,uselast",
            -- Auto open when a session is started and auto close when all sessions finish
            auto_toggle = false,
            -- Reopen dapview when switching to a different tab
            -- Can also be a function to dynamically choose when to follow, by returning a boolean
            -- If a function, receives the name of the adapter for the current session as an argument
            follow_tab = false,
         })
      end

      setupDapConfig()
      setupDapGoConfig()
      setupDapSigns()
      setupDapListeners()
      setupDapDisasm()
      setupDapViewConfig()
   end,
}
