local Path = require("cmake-tools.fs_path")
local FileAPI = require("cmake-tools.file_api")
local TargetModel = require("cmake-tools.target_model")
local Result = require("cmake-tools.result")
-- local utils = require("cmake-tools.utils") -- Fails lua check. Uncomment this for testing
local Types = require("cmake-tools.types")
local variants = require("cmake-tools.variants")
local Presets = require("cmake-tools.presets")
local kits = require("cmake-tools.kits")

---@class Config.BaseSettings
---@field env cmake.Environment
---@field build_dir string
---@field working_dir string
---@field use_preset boolean
---@field generate_options string[]
---@field build_options string[]
---@field show_disabled_build_presets boolean
---@field ctest_show_labels boolean
---@field ctest_extra_args string[]

---@class Config
---@field cmake_kits_path? string
---@field build_directory Path
---@field private _build_forward_slashes boolean
---@field query_directory Path
---@field reply_directory Path
---@field build_type string?
---@field variant? table<string,string>
---@field build_target string|string[]|nil
---@field private _build_target_from_preset boolean
---@field launch_target string?
---@field kit string?
---@field configure_preset string?
---@field build_preset string?
---@field test_preset string?
---@field selected_test string?
---@field base_settings Config.BaseSettings
---@field target_settings table<string,cmake.TargetSettings>
---@field executor cmake.BackendConfig
---@field runner cmake.BackendConfig
---@field env_script string
---@field cwd string
local Config = {}
Config.__index = Config

---@param const Const
---@return Config
function Config:new(const)
  local obj = {
    base_settings = {
      env = {},
      build_dir = "",
      working_dir = "${dir.binary}",
      use_preset = true,
      generate_options = {},
      build_options = {},
      show_disabled_build_presets = true,
      ctest_show_labels = false,
      ctest_extra_args = {},
    }, -- general config
    target_settings = {}, -- target specific config
    env_script = " ",
    cwd = vim.uv.cwd(),
    _build_target_from_preset = false,
  }
  setmetatable(obj, Config)

  obj:update_build_dir(const.cmake_build_directory, const.cmake_build_directory)

  obj.cmake_kits_path = const.cmake_kits_path
  obj.base_settings.generate_options = vim.deepcopy(const.cmake_generate_options or {})
  obj.base_settings.build_options = vim.deepcopy(const.cmake_build_options or {})
  obj.base_settings.use_preset = const.cmake_use_preset

  obj.base_settings.show_disabled_build_presets = const.cmake_show_disabled_build_presets
  obj.base_settings.ctest_show_labels = const.ctest_show_labels
  obj.base_settings.ctest_extra_args = vim.deepcopy(const.ctest_extra_args or {})

  obj.executor = vim.deepcopy(const.cmake_executor)
  obj.runner = vim.deepcopy(const.cmake_runner)

  return obj
end

---@return string
function Config:build_directory_path()
  if self._build_forward_slashes then
    return (self.build_directory.filename:gsub("\\", "/"))
  end
  return self.build_directory.filename
end

---@return boolean
function Config:has_build_directory()
  return self.build_directory:exists()
end

---The reason for storing no expand build directory is to make cwd selecting easier
---@return string
function Config:no_expand_build_directory_path()
  return self.base_settings.build_dir
end

---@param build_dir cmake.Directory string or a function returning string containing path to the build dir
---@param no_expand_build_dir? cmake.Directory when nil, the stored no-expand build dir is left untouched
function Config:update_build_dir(build_dir, no_expand_build_dir)
  if type(build_dir) == "function" then
    build_dir = build_dir()
  end
  if type(build_dir) ~= "string" then
    error("build_dir needs to be a string or function returning string path to the build_directory")
  end
  if type(no_expand_build_dir) == "function" then
    no_expand_build_dir = no_expand_build_dir()
  end
  if no_expand_build_dir ~= nil and type(no_expand_build_dir) ~= "string" then
    error(
      "no_expand_build_dir needs to be a string or function returning string path to the build_directory"
    )
  end

  local build_path = Path:new(build_dir)
  -- Neovim can supply absolute Windows paths with forward slashes. Preserve
  -- that spelling for session round trips, while Path keeps native joins.
  self._build_forward_slashes = Path.sep == "\\"
    and build_path:is_absolute()
    and not build_dir:find("\\", 1, true)
  if build_path:is_absolute() then
    self.build_directory = build_path
    self.query_directory = Path:new(build_dir, ".cmake", "api", "v1", "query")
    self.reply_directory = Path:new(build_dir, ".cmake", "api", "v1", "reply")
  else
    self.build_directory = Path:new(self.cwd, build_dir)
    self.query_directory = Path:new(self.cwd, build_dir, ".cmake", "api", "v1", "query")
    self.reply_directory = Path:new(self.cwd, build_dir, ".cmake", "api", "v1", "reply")
  end

  if no_expand_build_dir then
    self.base_settings.build_dir = Path:new(no_expand_build_dir):absolute()
  end
end

---Prepare build directory with macro expansion
---@param kit_list? cmake.Kit[]
---@return string
function Config:prepare_build_directory(kit_list)
  -- macro expansion:
  --       ${kit}
  --       ${kitGenerator}
  --       ${variant:xx}
  -- get the detailed info of the selected kit
  local build_dir = self:no_expand_build_directory_path()
  local kit = self.kit
  local variant = self.variant
  local kit_info = nil
  if kit_list then
    for _, item in ipairs(kit_list) do
      if item.name == kit then
        kit_info = item
      end
    end
  end
  build_dir = build_dir:gsub("${kit}", kit_info and kit_info.name or "")
  build_dir = build_dir:gsub("${kitGenerator}", kit_info and kit_info.generator or "")

  build_dir = build_dir:gsub("${variant:(%w+)}", function(v)
    if variant and variant[v] then
      return variant[v]
    end

    return ""
  end)

  return build_dir
end

---@return string[]
function Config:generate_options()
  return self.base_settings.generate_options and self.base_settings.generate_options or {}
end

---@return string[]
function Config:build_options()
  return self.base_settings.build_options and self.base_settings.build_options or {}
end

---@return boolean
function Config:show_disabled_build_presets()
  return self.base_settings.show_disabled_build_presets
end

---@return boolean
function Config:ctest_show_labels()
  return self.base_settings.ctest_show_labels
end

---@return string[]
function Config:ctest_extra_args()
  return self.base_settings.ctest_extra_args and self.base_settings.ctest_extra_args or {}
end

---@return cmake.Result
function Config:generate_build_directory()
  local build_directory = Path:new(self.build_directory)

  if not build_directory:mkdir({ parents = true }) then
    return Result:new(Types.CANNOT_CREATE_DIRECTORY, false, "cannot create directory")
  end
  return self:generate_query_files()
end

---@return cmake.Result
function Config:generate_query_files()
  return FileAPI.generate_query_files(self.query_directory)
end

---@return cmake.Result
function Config:get_cmake_files()
  return FileAPI.get_cmake_files(self.reply_directory)
end

---@param config Config
---@return string?
local function variant_build_type(config)
  if
    type(config.variant) == "table"
    and type(config.variant.buildType) == "string"
    and config.variant.buildType ~= ""
  then
    return config.variant.buildType
  end
  return nil
end

---@return cmake.Result
function Config:get_codemodel_targets()
  return FileAPI.get_codemodel_targets(
    self.reply_directory,
    self.build_type,
    variant_build_type(self)
  )
end

---@param codemodel_target cmake.TargetReference
---@return cmake.Target?
function Config:get_code_model_target_info(codemodel_target)
  return FileAPI.get_target_info(self.reply_directory, codemodel_target)
end

---@param generator_name? string
---@return boolean
local function uses_all_build_target(generator_name)
  if type(generator_name) ~= "string" or generator_name == "" then
    return false
  end
  return generator_name == "Visual Studio"
    or vim.startswith(generator_name, "Visual Studio ")
    or generator_name == "Xcode"
    or generator_name == "Green Hills MULTI"
end

---@return string?
function Config:get_generator_name()
  local generator = FileAPI.get_generator(self.reply_directory)
  if generator and generator.name ~= "" then
    return generator.name
  end
  local cache_path = Path:new(self.build_directory) / "CMakeCache.txt"
  if not cache_path:is_file() then
    return nil
  end
  local ok, lines = pcall(vim.fn.readfile, cache_path.filename)
  if not ok or type(lines) ~= "table" then
    return nil
  end
  for _, line in ipairs(lines) do
    local name = line:match("^CMAKE_GENERATOR:[^=]*=(.+)$")
    if name then
      name = name:gsub("\r$", "")
      if name ~= "" then
        return name
      end
    end
  end
  return nil
end

---@return "all"|"ALL_BUILD"
function Config:default_build_target()
  if uses_all_build_target(self:get_generator_name()) then
    return "ALL_BUILD"
  end
  return "all"
end

---Check if launch target is built
---@return cmake.Result
function Config:check_launch_target()
  -- 1. not configured
  local build_directory = Path:new(self.build_directory)
  if not build_directory:exists() then
    return Result:new(Types.NOT_CONFIGURED, nil, "You need to configure it first")
  end

  -- 2. not select launch target yet
  if not self.launch_target then
    return Result:new(Types.NOT_SELECT_LAUNCH_TARGET, nil, "You need to select launch target first")
  end

  local codemodel_targets = self:get_codemodel_targets()
  if codemodel_targets.code ~= Types.SUCCESS then
    return codemodel_targets
  end
  local references = codemodel_targets.data
  ---@cast references cmake.TargetReference[]
  for _, target in ipairs(references) do
    if self.launch_target == target["name"] then
      local target_info = self:get_code_model_target_info(target)
      if not target_info then
        return TargetModel.invalid_reply()
      end
      local type = target_info["type"]:lower():gsub("_", " ")
      if type ~= "executable" then
        -- 3. selected target cannot execute
        return Result:new(Types.NOT_EXECUTABLE, nil, "You need to select a executable target")
      end
      return Result:new(Types.SUCCESS, target_info, "Success")
    end
  end

  return Result:new(
    Types.NOT_A_LAUNCH_TARGET,
    nil,
    "Unable to find the following target: " .. self.launch_target
  )
end

---@param target_info? cmake.Target
---@return cmake.Result
function Config:get_launch_target_from_info(target_info)
  local artifact = target_info and target_info.artifacts and target_info.artifacts[1]
  if not artifact then
    return Result:new(Types.NOT_EXECUTABLE, nil, "Target has no executable artifact")
  end
  local target_path = TargetModel.resolve_path(self.build_directory, artifact.path)

  if not target_path:is_file() then
    return Result:new(
      Types.SELECTED_LAUNCH_TARGET_NOT_BUILT,
      target_path.filename,
      "Selected target is not built: " .. target_path.filename
    )
  end

  return Result:new(Types.SUCCESS, target_path.filename, "yeah, that's good")
end

---Retrieve launch target path
---@return cmake.Result
function Config:get_launch_target()
  local check_result = self:check_launch_target()
  if check_result.code ~= Types.SUCCESS then
    return check_result
  end
  local target_info = check_result.data
  ---@cast target_info cmake.Target

  return self:get_launch_target_from_info(target_info)
end

---Check if build target exists
---@return cmake.Result
function Config:check_build_target()
  -- 1. not configured
  local build_directory = Path:new(self.build_directory)
  if not build_directory:exists() then
    return Result:new(Types.NOT_CONFIGURED, nil, "You need to configure it first")
  end

  -- 2. not select build target yet
  ---@type string[]?
  local selected_targets
  if type(self.build_target) == "string" then
    selected_targets = { self.build_target }
  elseif type(self.build_target) == "table" and #self.build_target > 0 then
    selected_targets = self.build_target
  end
  if not selected_targets then
    return Result:new(Types.NOT_SELECT_BUILD_TARGET, nil, "You need to select Build target first")
  end
  for _, name in ipairs(selected_targets) do
    if type(name) ~= "string" then
      return Result:new(Types.NOT_SELECT_BUILD_TARGET, nil, "You need to select Build target first")
    end
  end

  local codemodel_targets = self:get_codemodel_targets()
  if codemodel_targets.code ~= Types.SUCCESS then
    return codemodel_targets
  end
  local references = codemodel_targets.data
  ---@cast references cmake.TargetReference[]
  ---@type table<string, cmake.TargetReference>
  local reference_by_name = {}
  for _, target in ipairs(references) do
    if reference_by_name[target["name"]] == nil then
      reference_by_name[target["name"]] = target
    end
  end

  ---@type cmake.Target?
  local first_target_info
  ---@type ("all"|"ALL_BUILD")?
  local default_target
  for _, target_name in ipairs(selected_targets) do
    local reference = reference_by_name[target_name]
    if reference then
      local target_info = self:get_code_model_target_info(reference)
      if not target_info then
        return TargetModel.invalid_reply()
      end
      if first_target_info == nil then
        first_target_info = target_info
      end
    else
      local is_synthetic = target_name == "all"
      if not is_synthetic and target_name == "ALL_BUILD" then
        default_target = default_target or self:default_build_target()
        is_synthetic = default_target == "ALL_BUILD"
      end
      if not is_synthetic then
        return Result:new(
          Types.NOT_A_BUILD_TARGET,
          nil,
          "Unable to find the following target: " .. target_name
        )
      end
      if first_target_info == nil then
        first_target_info = { name = target_name, type = "UTILITY" }
      end
    end
  end

  return Result:new(Types.SUCCESS, first_target_info, "Success")
end

---Retrieve build target path
---@return cmake.Result
function Config:get_build_target()
  local check_result = self:check_build_target()
  if check_result.code ~= Types.SUCCESS then
    return check_result
  end
  local target_info = check_result.data
  ---@cast target_info cmake.Target?
  local artifact = target_info and target_info.artifacts and target_info.artifacts[1]
  if not artifact then
    return Result:new(Types.NOT_A_BUILD_TARGET, nil, "Target has no artifact")
  end
  local target_path = TargetModel.resolve_path(self.build_directory, artifact.path)

  if not target_path:is_file() then
    return Result:new(
      Types.SELECTED_LAUNCH_TARGET_NOT_BUILT,
      nil,
      "Selected target is not built: " .. target_path.filename
    )
  end

  return Result:new(Types.SUCCESS, target_path.filename, "yeah, that's good")
end

---Check if this launch target is debuggable using variants.debuggable
---@return cmake.Result
function Config:validate_for_debugging()
  local build_type = self.build_type

  if not build_type or not variants.debuggable(build_type, self.cwd) then
    return Result:new(Types.CANNOT_DEBUG_LAUNCH_TARGET, false, "cannot debug it")
  end
  return Result:new(Types.SUCCESS, true, "Yeah, it may be")
end

---@return table<string,cmake.Target> targets Empty when the model cannot be read.
---@return cmake.Result? error
function Config:get_code_model_info()
  return TargetModel.info(self)
end

---@return cmake.Result
function Config:launch_targets()
  return TargetModel.list(self, { has_all = false, only_executable = true })
end

---@return cmake.Result
function Config:build_targets()
  return TargetModel.list(self, { has_all = true, only_executable = false })
end

---@return cmake.Result
function Config:launch_targets_with_sources()
  return TargetModel.list(self, { has_all = false, only_executable = true, query_sources = true })
end

function Config:update_targets()
  local revision = FileAPI.revision(self.reply_directory)
  self._virtual_targets =
    TargetModel.list(self, { has_all = false, only_executable = false, query_sources = true })
  local by_path = {}
  if
    self._virtual_targets
    and self._virtual_targets:is_ok()
    and self._virtual_targets.data.sources
  then
    for _, target in ipairs(self._virtual_targets.data.sources) do
      local key = Path.key(target.path)
      by_path[key] = by_path[key] or {}
      table.insert(by_path[key], { name = target.name, type = target.type })
    end
  end
  self._virtual_targets_by_path = by_path
  self._virtual_targets_context = {
    cwd = self.cwd,
    reply_directory = self.reply_directory.filename,
    build_type = self.build_type,
    variant_build_type = variant_build_type(self),
    revision = revision,
  }
end

---@param path string?
---@return {name:string,type:string}[]
function Config:targets_for_source(path)
  self:build_targets_with_sources()
  if type(path) ~= "string" or not self._virtual_targets_by_path then
    return {}
  end
  return self._virtual_targets_by_path[Path.key(path)] or {}
end

---@return cmake.Result
function Config:build_targets_with_sources()
  local context = self._virtual_targets_context
  if
    not self._virtual_targets
    or not context
    or context.cwd ~= self.cwd
    or context.reply_directory ~= self.reply_directory.filename
    or context.build_type ~= self.build_type
    or context.variant_build_type ~= variant_build_type(self)
    or context.revision ~= FileAPI.revision(self.reply_directory)
  then
    self:update_targets()
  end
  return self._virtual_targets
end

---Update build type from configure and build presets
function Config:update_build_type()
  local presets_exists = self.base_settings.use_preset and Presets.exists(self.cwd)
  if not presets_exists then
    return
  end
  local presets = Presets:parse(self.cwd)
  if not presets then
    return
  end
  if not self.configure_preset then
    return
  end
  local configure_preset =
    presets:get_configure_preset(self.configure_preset, { include_hidden = true })
  if not configure_preset then
    return
  end

  self.variant = nil
  self.build_type = configure_preset:get_build_type()

  if not self.build_preset then
    return
  end
  local build_preset = presets:get_build_preset(self.build_preset)
  if not build_preset then
    return
  end
  if build_preset.configurePreset and build_preset.configurePreset ~= self.configure_preset then
    return
  end
  if not configure_preset:is_multi_config() then
    return
  end
  local build_type_from_build_preset = build_preset:get_build_type()
  if not build_type_from_build_preset then
    return
  end

  local configuration_types = configure_preset:get_build_configuration_types()
  -- A multi-config generator supplies its own configurations when the cache
  -- variable is omitted. The selected build preset still determines the type.
  if not configuration_types then
    self.build_type = build_type_from_build_preset
    return
  end
  local exists = false
  for _, Item in ipairs(configuration_types) do
    if Item == build_type_from_build_preset then
      exists = true
      break
    end
  end
  if exists then
    self.build_type = build_type_from_build_preset
  end
end

---Set build target from explicit user selection, clearing preset-origin tracking
---@param target string|string[]|nil
function Config:set_build_target(target)
  self.build_target = target
  self._build_target_from_preset = false
end

---Update build target from build preset
---@param opts? { preserve_manual?: boolean }
function Config:update_build_target(opts)
  local preserve_manual = opts and opts.preserve_manual == true
  if preserve_manual and self.build_target ~= nil and not self._build_target_from_preset then
    return
  end

  local function clear_preset_target()
    if self._build_target_from_preset then
      self.build_target = nil
      self._build_target_from_preset = false
    end
  end

  local presets_exists = self.base_settings.use_preset and Presets.exists(self.cwd)
  if not presets_exists then
    clear_preset_target()
    return
  end

  local presets = Presets:parse(self.cwd)
  if not presets then
    clear_preset_target()
    return
  end

  if not self.build_preset then
    clear_preset_target()
    return
  end

  local build_preset = presets:get_build_preset(self.build_preset)
  if not build_preset or not build_preset:is_valid() then
    clear_preset_target()
    return
  end

  if not self.configure_preset then
    clear_preset_target()
    return
  end
  local configure_preset =
    presets:get_configure_preset(self.configure_preset, { include_hidden = true })
  if not configure_preset then
    clear_preset_target()
    return
  end

  local build_target = build_preset:get_build_target()
  if build_target ~= nil then
    self.build_target = build_target
    self._build_target_from_preset = true
  else
    clear_preset_target()
  end
end

---Without binaryDir, cmake --preset runs in the source directory.
---@param preset ConfigurePreset
function Config:use_preset_directory(preset)
  local dir = preset.binaryDirExpanded
  self:update_build_dir(dir and dir ~= "" and dir or self.cwd)
end

---Update build directory from kits or configure preset
function Config:update_build_directory()
  local kits_config = kits.parse(self.cmake_kits_path, self.cwd)
  if kits_config then
    local build_dir = self:prepare_build_directory(kits_config)
    self:update_build_dir(build_dir, self:no_expand_build_directory_path())
    return
  end

  local presets_exists = self.base_settings.use_preset and Presets.exists(self.cwd)
  if not presets_exists then
    return
  end
  local presets = Presets:parse(self.cwd)
  if presets then
    if not self.configure_preset then
      return
    end
    local configure_preset =
      presets:get_configure_preset(self.configure_preset, { include_hidden = true })
    if not configure_preset then
      return
    end

    -- binaryDir still contains preset macros, so keep it out of the stored
    -- no-expand build dir, which is only expanded for kits and variants
    self:use_preset_directory(configure_preset)
  end
end

return Config
