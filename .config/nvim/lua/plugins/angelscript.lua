-- サーバーと debug adapter は、VSCode 外で単体起動できるようにした Hazelight 拡張の fork から取る
local as = require("util.angelscript")

return {
  {
    "void2610/vscode-unreal-angelscript",
    name = as.plugin_name,
    branch = "neovim",
    lazy = true,
    build = "cd language-server && npm ci --no-audit --no-fund && node esbuild.js --production"
      .. " && cd ../extension && npm ci --no-audit --no-fund && node esbuild.js --production",
    init = function()
      vim.filetype.add({ extension = { as = "angelscript" } })
      -- AngelScript 用の treesitter パーサーは Hazelight の拡張文法に合わないので、構文の近い C++ で代用する
      vim.treesitter.language.register("cpp", "angelscript")
      as.apply_highlights()
      vim.api.nvim_create_autocmd("ColorScheme", { callback = as.apply_highlights })
      vim.api.nvim_create_autocmd("FileType", {
        pattern = "angelscript",
        callback = function(ev)
          vim.bo[ev.buf].commentstring = "// %s"
        end,
      })
    end,
  },

  {
    "nvim-treesitter/nvim-treesitter",
    opts = { ensure_installed = { "cpp" } },
  },

  {
    "neovim/nvim-lspconfig",
    dependencies = { as.plugin_name },
    opts = {
      servers = {
        angelscript = {
          mason = false,
          cmd = as.server_cmd(),
          filetypes = { "angelscript" },
          root_dir = as.root_dir,
          before_init = as.before_init,
          init_options = { watchScriptFiles = true },
          settings = { UnrealAngelscript = as.default_settings },
          handlers = as.handlers,
          on_attach = function(_, bufnr)
            vim.lsp.codelens.enable(true, { bufnr = bufnr })
          end,
          keys = {
            { "<leader>cA", as.api_picker, desc = "Angelscript API Search" },
            { "<leader>ct", function() vim.lsp.buf.typehierarchy("subtypes") end, desc = "Subtypes" },
            { "<leader>cT", function() vim.lsp.buf.typehierarchy("supertypes") end, desc = "Supertypes" },
          },
        },
      },
      setup = {
        angelscript = function()
          as.setup_commands()
        end,
      },
    },
  },

  {
    "mfussenegger/nvim-dap",
    optional = true,
    dependencies = { as.plugin_name },
    keys = {
      { "<leader>dS", as.stop_pie, desc = "Stop PIE (Angelscript)" },
    },
    opts = function()
      local dap = require("dap")
      local settings = as.default_settings
      dap.adapters.angelscript = {
        type = "executable",
        -- debug adapter は initialize の時点で Unreal へ繋ぐので、接続先を環境変数で先に渡す
        command = "env",
        args = {
          "ANGELSCRIPT_DEBUG_PORT=" .. settings.unrealConnectionPort,
          "node",
          as.plugin_dir() .. "/extension/dist/debugAdapter.js",
        },
      }
      dap.configurations.angelscript = {
        {
          type = "angelscript",
          request = "launch",
          name = "Attach to Unreal Editor",
          port = settings.unrealConnectionPort,
          dataBreakpoints = settings.dataBreakpoints,
          roots = function()
            local client = as.get_client(0)
            return as.workspace_roots(client and client.root_dir or vim.fn.getcwd())
          end,
        },
      }
    end,
  },
}
