-- Editor integrations own Neovim event registrations and compilation databases.
local Path = require("cmake-tools.fs_path")
local utils = require("cmake-tools.utils")
local Presets = require("cmake-tools.presets")
local file_picker = require("cmake-tools.file_picker")
local hints = require("cmake-tools.hints")
local scratch = require("cmake-tools.scratch")
local session = require("cmake-tools.session")

local M = {}
local regenerate_id
local group = vim.api.nvim_create_augroup("cmaketools", { clear = true })

local function clear_regenerate()
  if regenerate_id then
    vim.api.nvim_del_autocmd(regenerate_id)
    regenerate_id = nil
  end
end

---@param context cmake.ProjectContext
function M.configure_compile_commands(context)
  local const = context.settings
  local action = const.cmake_compile_commands_options.action
  if action == "soft_link" then
    M.compile_commands_from_soft_link(context)
  elseif action == "copy" then
    M.copy_compile_commands(context)
  elseif action == "lsp" then
    M.compile_commands_from_lsp(context)
  end
end

---@param context cmake.ProjectContext
---@param publish fun(source:string,destination:string)
local function publish_database(context, publish)
  local config = context.config
  local const = context.settings
  if not config:has_build_directory() then
    return
  end

  local source = config:build_directory_path() .. "/compile_commands.json"
  local target = const.cmake_compile_commands_options.target
  if type(target) == "function" then
    target = target()
  end
  local destination = target .. "/compile_commands.json"
  publish(source, destination)
end

---@param context cmake.ProjectContext
function M.copy_compile_commands(context)
  publish_database(context, utils.copyfile)
end

---@param context cmake.ProjectContext
function M.compile_commands_from_soft_link(context)
  publish_database(context, utils.softlink)
end

---@type ("clangd"|"ccls")[]
local supported_lsp_types = { "clangd", "ccls" }

---@param config Config
---@param new_config vim.lsp.ClientConfig
local function apply_clangd_config(config, new_config)
  local cmd = new_config.cmd
  if type(cmd) ~= "table" then
    return
  end
  local arg = "--compile-commands-dir=" .. config:build_directory_path()
  for index = #cmd, 1, -1 do
    if type(cmd[index]) == "string" and cmd[index]:find("^%-%-compile%-commands%-dir=") then
      table.remove(cmd, index)
    end
  end
  table.insert(cmd, arg)
end

---@param config Config
---@param new_config vim.lsp.ClientConfig
local function apply_ccls_config(config, new_config)
  new_config.init_options = new_config.init_options or {}
  new_config.init_options.compilationDatabaseDirectory = config:build_directory_path()
end

---@param client vim.lsp.Client
---@return integer[]
local function get_attached_buffers(client)
  local raw = type(client.attached_buffers) == "table" and vim.tbl_keys(client.attached_buffers)
    or vim.lsp.get_buffers_by_client_id(client.id)
  local buffers = {}
  for _, buf in ipairs(raw) do
    if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) then
      table.insert(buffers, buf)
    end
  end
  table.sort(buffers)
  return buffers
end

---@param client vim.lsp.Client
local function stop_client(client)
  if type(client.stop) == "function" then
    client:stop()
  else
    vim.lsp.stop_client(client.id)
  end
end

---@param context cmake.ProjectContext
function M.compile_commands_from_lsp(context)
  local config = context.config
  local const = context.settings
  if not config:has_build_directory() then
    return
  end

  local lsp_names = const.lsp_type and { const.lsp_type } or supported_lsp_types
  local has_legacy_restart = const.lsp_type ~= nil and vim.fn.exists(":LspRestart") == 2

  for _, lsp_name in ipairs(lsp_names) do
    for _, client in ipairs(vim.lsp.get_clients({ name = lsp_name })) do
      local root = client.config.root_dir
      if
        not (client.is_stopped and client:is_stopped())
        and type(root) == "string"
        and root ~= ""
        and vim.startswith(Path.key(config.cwd) .. "/", Path.key(root) .. "/")
      then
        if has_legacy_restart then
          vim.cmd("LspRestart " .. tostring(client.id))
        elseif vim.lsp.start then
          local new_config = vim.deepcopy(client.config)
          if lsp_name == "clangd" then
            apply_clangd_config(config, new_config)
          elseif lsp_name == "ccls" then
            apply_ccls_config(config, new_config)
          end

          local buffers = get_attached_buffers(client)
          if #buffers > 0 then
            local id = vim.lsp.start(new_config, {
              bufnr = buffers[1],
              reuse_client = function()
                return false
              end,
            })
            if id then
              for index = 2, #buffers do
                vim.lsp.buf_attach_client(buffers[index], id)
              end
              stop_client(client)
            end
          elseif vim.fn.has("nvim-0.11") == 1 then
            local id = vim.lsp.start(new_config, {
              attach = false,
              reuse_client = function()
                return false
              end,
            })
            if id then
              stop_client(client)
            end
          end
        end
      end
    end
  end
end

---@param context? cmake.ProjectContext
---@param new_config vim.lsp.ClientConfig
function M.clangd_on_new_config(context, new_config)
  if not context then
    return
  end
  context.settings.lsp_type = "clangd"
  apply_clangd_config(context.config, new_config)
end

---@param context? cmake.ProjectContext
---@param new_config vim.lsp.ClientConfig
function M.ccls_on_new_config(context, new_config)
  if not context then
    return
  end
  context.settings.lsp_type = "ccls"
  apply_ccls_config(context.config, new_config)
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
function M.create_regenerate_on_save_autocmd(context, api, current_context)
  local config = context.config
  local const = context.settings
  clear_regenerate()
  if not const.cmake_regenerate_on_save then
    return
  end

  local cmake_files = file_picker.get_cmake_files(config)

  local pattern = {}
  for _, item in ipairs(cmake_files) do
    local ss = tostring(item):gsub("\\", "/")
    ss = ss:gsub("{", "\\{")
    ss = ss:gsub("}", "\\}")
    ss = ss:gsub("?", "\\?")
    ss = ss:gsub(",", "\\,")
    table.insert(pattern, config.cwd:gsub("\\", "/") .. "/" .. ss)
  end

  local cwd = config.cwd
  if require("cmake-tools.osys").iswin32 then
    cwd = config.cwd:gsub("\\", "/")
  end

  local presets_exists = config.base_settings.use_preset and Presets.exists(config.cwd)
  if presets_exists then
    for _, item in ipairs({
      "CMakePresets.json",
      "CMakeUserPresets.json",
      "cmake-presets.json",
      "cmake-user-presets.json",
    }) do
      table.insert(pattern, cwd .. "/" .. item)
    end
  else
    for _, item in ipairs({
      "CMakeVariants.json",
      "CMakeVariants.yaml",
      "cmake-variants.yaml",
      "cmake-variants.json",
      "CMakeKits.json",
      "cmake-kits.json",
    }) do
      table.insert(pattern, cwd .. "/" .. item)
    end
  end

  if #pattern ~= 0 then
    -- for cmake files
    regenerate_id = vim.api.nvim_create_autocmd("BufWritePre", {
      group = group,
      pattern = pattern,
      callback = function()
        local buf = vim.api.nvim_get_current_buf()
        -- Check if buffer is actually modified, and only if it is modified,
        -- execute the :CMakeGenerate, otherwise return. This is to avoid unnecessary regenerattion
        if vim.bo[buf].modified then
          local snapshot = context:snapshot()
          vim.api.nvim_create_autocmd("BufWritePost", {
            group = group,
            once = true,
            buffer = buf,
            callback = function()
              if current_context():is_current(snapshot) then
                api.generate({ bang = false, fargs = {} }, nil)
              end
            end,
          })
        end
      end,
    })
  end
end

---@param current_context cmake.CurrentContext
---@param api cmake.Api
function M.register_autocmd(current_context, api)
  vim.api.nvim_clear_autocmds({ group = group })
  regenerate_id = nil

  vim.api.nvim_create_autocmd("DirChanged", {
    group = group,
    callback = function()
      local context = current_context()
      if not context:switch(vim.uv.cwd()) then
        return
      end
      clear_regenerate()
      if not api.is_cmake_project() then
        return
      end
      M.create_regenerate_on_save_autocmd(current_context(), api, current_context)
      M.register_autocmd_provided_by_users(api)
      M.register_scratch_buffer(
        context,
        api,
        context.config.executor.name,
        context.config.runner.name,
        current_context
      )
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      local context = current_context()
      if api.is_cmake_project() or session.exists(context.editor_cwd) then
        context:save()
      end
    end,
  })

  if api.is_cmake_project() then
    M.create_regenerate_on_save_autocmd(current_context(), api, current_context)
  end

  if current_context().settings.cmake_virtual_text_support then
    vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
      group = group,
      callback = function(ev)
        local targets = {}
        if api.is_cmake_project() then
          targets = current_context().config:targets_for_source(ev.file)
        end
        hints.show(ev.buf, targets)
      end,
    })
  end
end

---@param api cmake.Api
function M.register_autocmd_provided_by_users(api)
  if api.is_cmake_project() then
    vim.api.nvim_exec_autocmds("User", { pattern = "CMakeToolsEnterProject" })
  end
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param executor string
---@param runner string
---@param current_context cmake.CurrentContext
function M.register_scratch_buffer(context, api, executor, runner, current_context)
  if api.is_cmake_project() and context.settings.cmake_use_scratch_buffer then
    local snapshot = context:snapshot()
    vim.schedule(function()
      if current_context():is_current(snapshot) then
        scratch.create(executor, runner)
      end
    end)
  end
end

return M
