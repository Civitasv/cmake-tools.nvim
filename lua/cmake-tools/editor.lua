-- Editor integrations own Neovim event registrations and compilation databases.
local utils = require("cmake-tools.utils")
local Presets = require("cmake-tools.presets")
local file_picker = require("cmake-tools.file_picker")
local hints = require("cmake-tools.hints")
local scratch = require("cmake-tools.scratch")

local M = {}
local regenerate_id
local group = vim.api.nvim_create_augroup("cmaketools", { clear = true })

local function clear_regenerate()
  if regenerate_id then
    vim.api.nvim_del_autocmd(regenerate_id)
    regenerate_id = nil
  end
end

function M.configure_compile_commands(context, api)
  local const = context.settings
  local action = const.cmake_compile_commands_options.action
  if action == "soft_link" then
    api.compile_commands_from_soft_link()
  elseif action == "copy" then
    api.copy_compile_commands()
  elseif action == "lsp" then
    api.compile_commands_from_lsp()
  end
end

function M.copy_compile_commands(context)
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
  utils.copyfile(source, destination)
end

function M.compile_commands_from_soft_link(context)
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
  utils.softlink(source, destination)
end

function M.compile_commands_from_lsp(context, api)
  local config = context.config
  local const = context.settings
  if not config:has_build_directory() or not const.lsp_type then
    return
  end

  local get_clients = vim.lsp.get_clients or vim.lsp.get_active_clients
  for _, client in ipairs(get_clients({ name = const.lsp_type })) do
    local root = client.config.root_dir
    if root and root:gsub("\\", "/"):lower() == config.cwd:gsub("\\", "/"):lower() then
      local buffers = vim.lsp.get_buffers_by_client_id(client.id)
      if vim.fn.exists(":LspRestart") == 2 then
        vim.cmd("LspRestart " .. tostring(client.id))
      elseif vim.lsp.start and #buffers > 0 then
        local new_config = vim.deepcopy(client.config)
        if const.lsp_type == "clangd" then
          api.clangd_on_new_config(new_config)
        else
          api.ccls_on_new_config(new_config)
        end
        local id = vim.lsp.start(new_config, {
          bufnr = buffers[1],
          reuse_client = function()
            return false
          end,
        })
        if id then
          for _, buf in ipairs(buffers) do
            vim.lsp.buf_attach_client(buf, id)
          end
          vim.lsp.stop_client(client.id)
        end
      end
    end
  end
end

function M.clangd_on_new_config(context, new_config)
  local config = context.config
  local const = context.settings
  const.lsp_type = "clangd"

  local arg = "--compile-commands-dir=" .. config:build_directory_path()
  for index = #new_config.cmd, 1, -1 do
    if new_config.cmd[index]:find("^%-%-compile%-commands%-dir=") then
      table.remove(new_config.cmd, index)
    end
  end
  table.insert(new_config.cmd, arg)
end

function M.ccls_on_new_config(context, new_config)
  local config = context.config
  local const = context.settings
  const.lsp_type = "ccls"

  new_config.init_options.compilationDatabaseDirectory = config:build_directory_path()
end

function M.create_regenerate_on_save_autocmd(context, api, current_context)
  local config = context.config
  local const = context.settings
  clear_regenerate()
  if not const.cmake_regenerate_on_save then
    return
  end

  local cmake_files = file_picker.get_cmake_files()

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
        if vim.api.nvim_buf_get_option(buf, "modified") then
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

function M.register_autocmd(current_context, api, sync_config)
  vim.api.nvim_clear_autocmds({ group = group })
  regenerate_id = nil

  vim.api.nvim_create_autocmd("DirChanged", {
    group = group,
    callback = function()
      local context = current_context()
      if not context:switch(vim.loop.cwd()) then
        return
      end
      sync_config()
      clear_regenerate()
      if not api.is_cmake_project() then
        return
      end
      api.create_regenerate_on_save_autocmd()
      api.register_autocmd_provided_by_users()
      api.register_scratch_buffer(context.config.executor.name, context.config.runner.name)
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      current_context():save()
    end,
  })

  if api.is_cmake_project() then
    api.create_regenerate_on_save_autocmd()
  end

  if current_context().settings.cmake_virtual_text_support then
    vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
      group = group,
      callback = function(ev)
        local targets = {}
        if api.is_cmake_project() then
          local all_targets = current_context().config:build_targets_with_sources()
          if all_targets and all_targets:is_ok() and all_targets.data.sources then
            for _, target in ipairs(all_targets.data.sources) do
              if target.path:gsub("\\", "/"):lower() == ev.file:gsub("\\", "/"):lower() then
                table.insert(targets, { name = target.name, type = target.type })
              end
            end
          end
        end
        hints.show(ev.buf, targets)
      end,
    })
  end
end

function M.register_autocmd_provided_by_users(api)
  if api.is_cmake_project() then
    vim.api.nvim_exec_autocmds("User", { pattern = "CMakeToolsEnterProject" })
  end
end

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
