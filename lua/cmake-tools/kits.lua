local kits = {}

-- checks if there is a cmake-kits.json file and parses it to a Lua table
---@param global_kits_path? string
---@param cwd string
---@return cmake.Kit[]?
function kits.parse(global_kits_path, cwd)
  -- helper function to find the config file
  -- returns file path if found, nil otherwise
  local function findcfg()
    local files = vim.fn.readdir(cwd)

    -- it will use local kits path first,
    -- otherwise, it will use global kits path
    local file = global_kits_path
    for _, f in ipairs(files) do -- iterate over files in current directory
      if f == "cmake-kits.json" or f == "CMakeKits.json" then -- if a kits config file is found
        file = vim.fn.resolve(cwd .. "/" .. f)
        break
      end
    end
    return file
  end

  -- start parsing
  local config = nil

  local file = findcfg() -- check for config file
  if file then -- if one is found ...
    file = vim.fs.normalize(file)
    if file:match(".*%.json$") and vim.fn.filereadable(file) == 1 then -- .. and is a json file
      local content = table.concat(vim.fn.readfile(file), "\n"):gsub("^\239\187\191", "")
      config = vim.json.decode(content)
    end
  end

  return config
end

-- returns a list of descriptions of all kits
---@param global_kits_path? string
---@param cwd string
---@return string[]
function kits.get(global_kits_path, cwd)
  -- start parsing
  local config = kits.parse(global_kits_path, cwd)
  local res = {}
  if config then -- if a config is found
    for _, item in ipairs(config) do
      local name = item.name
      table.insert(res, name)
    end
  end
  return res
end

---@param kit_name? string
---@param cwd string
---@param global_kits_path? string
---@return cmake.Kit?
function kits.get_by_name(kit_name, cwd, global_kits_path)
  local config = kits.parse(global_kits_path, cwd)
  if config then
    for _, item in ipairs(config) do
      local name = item.name
      if name == kit_name then
        return item
      end
    end
  end
  return nil
end

---Arguments are literal. Only the backend knows how to quote its shell.
---@param kit_name? string
---@param _escape boolean Retained for callers of the legacy helper.
---@param cwd string
---@param global_kits_path? string
---@return {env: table<string,string>, env_script: string, args: string[]}
function kits.build_env_and_args(kit_name, _escape, cwd, global_kits_path)
  local kit = kits.get_by_name(kit_name, cwd, global_kits_path) or {}
  local args, env = {}, {}
  for lang, compiler in pairs(kit.compilers or {}) do
    table.insert(args, "-DCMAKE_" .. lang .. "_COMPILER:FILEPATH=" .. compiler)
  end
  if kit.linker then
    table.insert(args, "-DCMAKE_LINKER=" .. kit.linker)
  end
  if kit.generator then
    table.insert(args, "-G" .. kit.generator)
  end
  if kit.host_architecture then
    table.insert(args, "-Thost=" .. kit.host_architecture)
  end
  if kit.target_architecture then
    table.insert(args, "-A" .. kit.target_architecture)
  end
  if kit.toolchainFile then
    table.insert(args, "-DCMAKE_TOOLCHAIN_FILE:FILEPATH=" .. kit.toolchainFile)
  end
  for key, value in pairs(kit.cmakeSettings or {}) do
    local setting = type(value) == "boolean" and ":BOOL=" .. tostring(value):upper()
      or ":STRING=" .. tostring(value)
    table.insert(args, "-D" .. key .. setting)
  end
  for key, value in pairs(kit.environmentVariables or {}) do
    env[key] = tostring(value)
  end
  return { env = env, env_script = kit.environmentSetupScript or " ", args = args }
end

return kits
