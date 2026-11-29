local M = {}

M.plugin_name = "vscode-unreal-angelscript"

-- VSCode 拡張の package.json にある既定値。サーバーは settings の各階層が揃っている前提で読むので全部渡す
M.default_settings = {
  insertParenthesisOnFunctionCompletion = false,
  diagnosticsForUnrealNamingConvention = true,
  markUnreadVariablesAsUnused = false,
  mathCompletionShortcuts = true,
  correctFloatLiteralsWhenExpectingDoublePrecision = false,
  unrealConnectionPort = 27099,
  inlayHints = {
    inlayHintsEnabled = true,
    parameterHintsForConstants = true,
    parameterHintsForComplexExpressions = true,
    parameterReferenceHints = true,
    parameterHintsForSingleParameterFunctions = false,
    typeHintsForAutos = true,
    typeHintsForAutoIgnoredTypes = {},
    parameterHintsIgnoredParameterNames = {
      "Object",
      "Actor",
      "FunctionName",
      "Value",
      "InValue",
      "NewValue",
      "Condition",
      "Parameters",
      "Params",
    },
    parameterHintsIgnoredFunctionNames = {},
  },
  inlineValues = {
    showInlineValueForLocalVariables = true,
    showInlineValueForParameters = true,
    showInlineValueForMemberAssignment = true,
    showInlineValueForFunctionThisObject = true,
  },
  scriptIgnorePatterns = { "**/Saved/**", "**/.plastic/**" },
  codeLenses = {
    showCreateBlueprintClasses = { "AActor", "UUserWidget" },
  },
  dataBreakpoints = {
    cppBreakpoints = { enable = false, triggerCount = 1 },
    asBreakpoints = { triggerCount = -1 },
  },
  projectCodeGeneration = {
    enable = false,
    generators = {},
  },
  completion = {
    dependencyRestrictions = {},
  },
}

function M.plugin_dir()
  local plugin = require("lazy.core.config").plugins[M.plugin_name]
  return plugin and plugin.dir or (vim.fn.stdpath("data") .. "/lazy/" .. M.plugin_name)
end

function M.server_cmd()
  return { "node", M.plugin_dir() .. "/language-server/dist/server.js", "--stdio" }
end

local function is_dir(path)
  return vim.fn.isdirectory(path) == 1
end

-- モジュール名は Script フォルダからの相対パスで決まるので、.uproject の隣の Script をルートにする
function M.find_project(path)
  return vim.fs.root(path, function(name)
    return name:match("%.uproject$") ~= nil
  end)
end

function M.script_roots(project)
  local roots = {}
  if is_dir(project .. "/Script") then
    table.insert(roots, project .. "/Script")
  end
  for _, pattern in ipairs({ "*/Script", "*/*/Script" }) do
    for _, dir in ipairs(vim.fn.globpath(project .. "/Plugins", pattern, false, true)) do
      if is_dir(dir) then
        table.insert(roots, dir)
      end
    end
  end
  return roots
end

function M.root_dir(bufnr, on_dir)
  local path = vim.api.nvim_buf_get_name(bufnr)
  local project = M.find_project(path)
  if project then
    local roots = M.script_roots(project)
    on_dir(roots[1] or project)
    return
  end
  local script = vim.fs.find("Script", { path = vim.fs.dirname(path), upward = true, type = "directory" })[1]
  on_dir(script or vim.fs.dirname(path))
end

function M.workspace_roots(root_dir)
  local project = M.find_project(root_dir)
  local roots = project and M.script_roots(project) or {}
  if not vim.tbl_contains(roots, root_dir) then
    table.insert(roots, 1, root_dir)
  end
  return roots
end

-- params.workspaceFolders は client.workspace_folders と同じテーブルなので、その場で足すとファイル監視の対象にも入る
function M.before_init(params, config)
  local folders = params.workspaceFolders
  if type(folders) ~= "table" then
    return
  end
  local known = {}
  for _, folder in ipairs(folders) do
    known[folder.uri] = true
  end
  for _, dir in ipairs(M.workspace_roots(config.root_dir)) do
    local uri = vim.uri_from_fname(dir)
    if not known[uri] then
      table.insert(folders, { uri = uri, name = dir })
    end
  end
end

function M.get_client(bufnr)
  return vim.lsp.get_clients({ name = "angelscript", bufnr = bufnr })[1] or vim.lsp.get_clients({ name = "angelscript" })[1]
end

-- サーバーが渡す URI は小文字化されていて実在のバッファと一致しないため、コマンドを呼んだバッファを保存する
local function save_then(bufnr, client, command, argument)
  local modified = vim.api.nvim_buf_is_valid(bufnr) and vim.bo[bufnr].modified
  if modified then
    vim.api.nvim_buf_call(bufnr, function()
      vim.cmd("silent write")
    end)
  end
  -- 保存直後だと Unreal 側のホットリロードが終わっておらず新しいクラスが見えないため、VSCode 拡張と同じく待つ
  vim.defer_fn(function()
    client:exec_cmd({ title = command, command = command, arguments = { argument } })
  end, modified and 300 or 0)
end

function M.setup_commands()
  local commands = vim.lsp.commands
  -- 括弧の補完は blink.cmp の auto_brackets に任せる
  commands["angelscript.paren"] = function() end
  commands["angelscript.saveAndCreateBlueprint"] = function(cmd, ctx)
    save_then(ctx.bufnr, vim.lsp.get_client_by_id(ctx.client_id), "angelscript.createBlueprint", cmd.arguments[2])
  end
  commands["angelscript.saveAndEditAsset"] = function(cmd, ctx)
    save_then(ctx.bufnr, vim.lsp.get_client_by_id(ctx.client_id), "angelscript.editAsset", cmd.arguments[2])
  end
  -- 空のファイルに出るテンプレート挿入のコードレンズ
  commands["editor.action.insertSnippet"] = function(cmd)
    local snippet = cmd.arguments and cmd.arguments[1] and cmd.arguments[1].snippet
    if snippet then
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      vim.snippet.expand(snippet)
    end
  end
end

M.handlers = {
  ["angelscript/wantSave"] = function()
    vim.schedule(function()
      vim.cmd("silent! wall")
    end)
  end,
}

-- semantic token は "as_" 接頭辞付きの独自の型名で来るので、既存の treesitter のグループへ繋ぐ
M.semantic_links = {
  namespace = "@module",
  template_base_type = "@type",
  parameter = "@variable.parameter",
  local_variable = "@variable",
  member_variable = "@variable.member",
  member_accessor = "@property",
  global_variable = "@constant",
  global_accessor = "@property",
  member_function = "@function.method",
  global_function = "@function",
  unknown_error = "DiagnosticUnderlineError",
  typename = "@type",
  typename_actor = "@type",
  typename_component = "@type",
  typename_struct = "@type",
  typename_event = "@type",
  typename_delegate = "@type",
  typename_primitive = "@type.builtin",
  access_specifier = "@keyword.modifier",
}

function M.apply_highlights()
  for name, link in pairs(M.semantic_links) do
    vim.api.nvim_set_hl(0, "@lsp.type.as_" .. name .. ".angelscript", { link = link, default = true })
  end
end

local function api_item(api)
  local kind = ({ namespace = "Namespace", ["function"] = "Function", property = "Property" })[api.type] or "Text"
  return { text = api.label, label = api.label, api = api, kind = kind }
end

-- vscode-jsonrpc は配列の params を引数へ展開して渡すので、引数 1 つを配列で包む
local function api_request_sync(client, bufnr, method, param)
  local result = client:request_sync(method, { param }, 2000, bufnr)
  return result and result.result
end

local function api_details(client, bufnr, item)
  if item.api.type == "namespace" then
    return "# " .. item.api.label .. "\n\n<CR> で中身を開く"
  end
  item.details = item.details or api_request_sync(client, bufnr, "angelscript/getAPIDetails", item.api.data)
  return item.details or "(詳細を取得できませんでした)"
end

-- VSCode 拡張のサイドバーにある API ブラウザ。root を渡すと名前空間の中身、無ければ全体を検索する
function M.api_picker(root, bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local client = M.get_client(bufnr)
  if not client then
    vim.notify("angelscript の LSP が起動していません", vim.log.levels.WARN)
    return
  end
  Snacks.picker({
    title = root and ("Angelscript API: " .. root) or "Angelscript API",
    live = root == nil,
    format = function(item)
      local icon, hl = Snacks.util.icon(item.kind, "lsp")
      return { { icon, hl }, { " " }, { item.label } }
    end,
    finder = function(_, ctx)
      -- 検索語が空のときは VSCode のツリーと同じく最上位の名前空間を並べ、そこから辿れるようにする
      local browsing = root ~= nil or ctx.filter.search == ""
      local method = browsing and "angelscript/getAPI" or "angelscript/getAPISearch"
      local param = browsing and (root or "") or ctx.filter.search
      return function(cb)
        local results
        -- finder の coroutine の中から LSP の要求を出すと戻ってこないため、メインループから出して結果を待つ
        vim.schedule(function()
          client:request(method, { param }, function(_, result)
            results = result or {}
            ctx.async:resume()
          end, bufnr)
        end)
        ctx.async:suspend()
        for _, api in ipairs(results or {}) do
          cb(api_item(api))
        end
      end
    end,
    preview = function(ctx)
      ctx.preview:reset()
      ctx.preview:set_lines(vim.split(api_details(client, bufnr, ctx.item), "\n"))
      ctx.preview:highlight({ ft = "markdown" })
    end,
    confirm = function(picker, item)
      if item and item.api.type == "namespace" then
        picker:close()
        M.api_picker(item.api.id, bufnr)
      end
    end,
  })
end

function M.stop_pie()
  local session = require("dap").session()
  if not session then
    vim.notify("Angelscript のデバッグセッションがありません", vim.log.levels.WARN)
    return
  end
  session:request("angelscript/stopPIE", vim.empty_dict(), function() end)
end

return M
