local Result = require("cmake-tools.result")
local Types = require("cmake-tools.types")
local log = require("cmake-tools.log")
local osys = require("cmake-tools.osys")

local scanner = {}

local MAX_CONCURRENCY = 8
local VERSION_TIMEOUT_MS = 5000
local EMPTY_DICT_MT = getmetatable(vim.empty_dict())

---@type table<string, boolean>
local EXCLUDED_PREFIXES = {
  c89 = true,
  c99 = true,
  c11 = true,
  musl = true,
  diet = true,
  afl = true,
  hfuzz = true,
  color = true,
  ccache = true,
  distcc = true,
}

---@class cmake.ScannerMatch
---@field prefix string
---@field family "gcc"|"clang"
---@field version_suffix string
---@field ext string

---@class cmake.ScannerCandidate
---@field order integer
---@field entry string
---@field c_path string
---@field cxx_path? string
---@field match cmake.ScannerMatch

---@class cmake.ScannerProbed
---@field order integer
---@field c_path string
---@field cxx_path? string
---@field base_name string

---@param kits_path? string
---@return string path
---@return boolean is_default
local function resolve_kits_path(kits_path)
  if type(kits_path) == "string" and vim.trim(kits_path) ~= "" then
    return vim.fs.normalize(vim.trim(kits_path)), false
  end
  local default_path = vim.fs.joinpath(vim.fn.stdpath("config"), "cmake-tools", "cmake-kits.json")
  return vim.fs.normalize(default_path), true
end

---@param path string
---@param is_windows boolean
---@return string
local function path_key(path, is_windows)
  local normalized = vim.fs.normalize(path)
  return is_windows and normalized:lower() or normalized
end

---@param raw_path string
---@param is_windows boolean
---@return string[]
local function split_path_env(raw_path, is_windows)
  local separator = is_windows and ";" or ":"
  local segments = vim.split(raw_path, separator, { plain = true })
  local dirs = {}
  local seen = {}

  for _, segment in ipairs(segments) do
    local dir = vim.trim(segment)
    if dir:sub(1, 1) == '"' and dir:sub(-1) == '"' and #dir >= 2 then
      dir = vim.trim(dir:sub(2, -2))
    end
    if dir ~= "" then
      local key = path_key(dir, is_windows)
      if not seen[key] then
        seen[key] = true
        table.insert(dirs, dir)
      end
    end
  end

  return dirs
end

---@param suffix string
---@return boolean
local function is_version_suffix(suffix)
  if suffix == "" then
    return true
  end
  if suffix:sub(1, 1) ~= "-" then
    return false
  end
  local rest = suffix:sub(2)
  if rest == "" or rest:sub(1, 1) == "." or rest:sub(-1) == "." or rest:find("..", 1, true) then
    return false
  end
  return rest:match("^[%d%.]+$") ~= nil
end

---@param filename string
---@param is_windows boolean
---@return cmake.ScannerMatch?
local function match_c_compiler(filename, is_windows)
  if type(filename) ~= "string" or filename == "" then
    return nil
  end

  local stem, ext = filename:match("^(.-)(%.[eE][xX][eE])$")
  if not stem then
    stem, ext = filename, ""
  end

  local normalized = is_windows and stem:lower() or stem
  ---@type ("gcc"|"clang")[]
  local families = { "gcc", "clang" }

  for _, family in ipairs(families) do
    if normalized == family then
      return { prefix = "", family = family, version_suffix = "", ext = ext }
    end

    if normalized:sub(1, #family + 1) == family .. "-" then
      local suffix = normalized:sub(#family + 1)
      if is_version_suffix(suffix) then
        return { prefix = "", family = family, version_suffix = suffix, ext = ext }
      end
    end

    local search_from = 1
    while true do
      local idx = normalized:find("-" .. family, search_from, true)
      if not idx then
        break
      end
      local suffix = normalized:sub(idx + 1 + #family)
      if suffix == "" or (suffix:sub(1, 1) == "-" and is_version_suffix(suffix)) then
        local prefix = stem:sub(1, idx - 1)
        local prefix_lower = normalized:sub(1, idx - 1)
        if prefix ~= "" and not EXCLUDED_PREFIXES[prefix_lower] then
          return {
            prefix = prefix,
            family = family,
            version_suffix = suffix,
            ext = ext,
          }
        end
      end
      search_from = idx + 1
    end
  end

  return nil
end

---@param path string
---@return boolean
local function is_executable_file(path)
  local st = vim.uv.fs_stat(path)
  if not st or st.type ~= "file" then
    return false
  end
  return vim.fn.executable(path) == 1
end

---@param match cmake.ScannerMatch
---@return integer
local function match_priority(match)
  if match.prefix == "" and match.version_suffix == "" then
    return 0
  end
  if match.prefix == "" then
    return 1
  end
  if match.version_suffix == "" then
    return 2
  end
  return 3
end

---@param match cmake.ScannerMatch
---@return string
local function companion_cxx_name(match)
  local cxx_family = match.family == "gcc" and "g++" or "clang++"
  local prefix = match.prefix ~= "" and (match.prefix .. "-") or ""
  return prefix .. cxx_family .. match.version_suffix .. match.ext
end

---@param raw_path string
---@param is_windows boolean
---@return cmake.ScannerCandidate[]
local function discover_candidates(raw_path, is_windows)
  local dirs = split_path_env(raw_path, is_windows)
  ---@type cmake.ScannerCandidate[]
  local candidates = {}
  ---@type table<string, boolean>
  local seen_realpaths = {}
  local order = 0

  for _, dir in ipairs(dirs) do
    local handle = vim.uv.fs_scandir(dir)
    if handle then
      ---@type string[]
      local entries = {}
      ---@type table<string, string>
      local entry_lookup = {}

      while true do
        local name, entry_type = vim.uv.fs_scandir_next(handle)
        if not name then
          break
        end
        if entry_type ~= "directory" then
          table.insert(entries, name)
          local lookup_key = is_windows and name:lower() or name
          if not entry_lookup[lookup_key] then
            entry_lookup[lookup_key] = name
          end
        end
      end

      ---@type {entry:string, match:cmake.ScannerMatch}[]
      local matched = {}
      for _, name in ipairs(entries) do
        local match = match_c_compiler(name, is_windows)
        if match then
          table.insert(matched, { entry = name, match = match })
        end
      end

      table.sort(matched, function(a, b)
        local pa = match_priority(a.match)
        local pb = match_priority(b.match)
        if pa ~= pb then
          return pa < pb
        end
        return a.entry < b.entry
      end)

      for _, item in ipairs(matched) do
        local full_c = vim.fs.joinpath(dir, item.entry)
        if is_executable_file(full_c) then
          local resolved = vim.uv.fs_realpath(full_c) or full_c
          local dedup_key = item.match.family .. "\0" .. path_key(resolved, is_windows)
          if not seen_realpaths[dedup_key] then
            seen_realpaths[dedup_key] = true

            local expected_cxx = companion_cxx_name(item.match)
            local lookup_key = is_windows and expected_cxx:lower() or expected_cxx
            local actual_cxx_entry = entry_lookup[lookup_key]
            local cxx_path = nil
            if actual_cxx_entry then
              local full_cxx = vim.fs.joinpath(dir, actual_cxx_entry)
              if is_executable_file(full_cxx) then
                cxx_path = vim.fs.normalize(full_cxx)
              end
            end

            order = order + 1
            table.insert(candidates, {
              order = order,
              entry = item.entry,
              c_path = vim.fs.normalize(full_c),
              cxx_path = cxx_path,
              match = item.match,
            })
          end
        end
      end
    end
  end

  return candidates
end

---@param stdout? string
---@param stderr? string
---@return string? version
---@return boolean is_apple_clang
local function parse_version_output(stdout, stderr)
  local output = (stdout and stdout ~= "") and stdout or (stderr or "")
  local first_line = nil
  for _, line in ipairs(vim.split(output, "\n", { plain = true })) do
    local trimmed = vim.trim(line)
    if trimmed ~= "" then
      first_line = trimmed
      break
    end
  end

  if not first_line then
    return nil, false
  end

  local lower = first_line:lower()
  local is_apple_clang = lower:find("apple clang", 1, true) ~= nil
    or lower:find("apple llvm", 1, true) ~= nil

  local version = first_line:match("[vV]ersion%s+(%d+%.%d+%.%d+)")
    or first_line:match("[vV]ersion%s+(%d+%.%d+)")

  if not version then
    local after_parens = first_line:match("%)([^%)]*)$")
    if after_parens then
      version = after_parens:match("(%d+%.%d+%.%d+)") or after_parens:match("(%d+%.%d+)")
    end
  end

  if not version then
    version = first_line:match("(%d+%.%d+%.%d+)") or first_line:match("(%d+%.%d+)")
  end

  return version, is_apple_clang
end

---@param candidate cmake.ScannerCandidate
---@param is_apple_clang boolean
---@param version? string
---@return string
local function build_base_name(candidate, is_apple_clang, version)
  local family_label
  if is_apple_clang then
    family_label = "Apple Clang"
  elseif candidate.match.family == "gcc" then
    family_label = "GCC"
  else
    family_label = "Clang"
  end

  local parts = {}
  if candidate.match.prefix ~= "" then
    table.insert(parts, candidate.match.prefix)
  end
  table.insert(parts, family_label)
  if version and version ~= "" then
    table.insert(parts, version)
  end
  return table.concat(parts, " ")
end

---@param probed cmake.ScannerProbed[]
---@return cmake.Kit[]
local function build_scanned_kits(probed)
  table.sort(probed, function(a, b)
    return a.order < b.order
  end)

  ---@type table<string, integer>
  local name_counts = {}
  for _, item in ipairs(probed) do
    name_counts[item.base_name] = (name_counts[item.base_name] or 0) + 1
  end

  ---@type cmake.Kit[]
  local result = {}
  for _, item in ipairs(probed) do
    local name = item.base_name
    if name_counts[name] > 1 then
      name = string.format("%s (%s)", name, item.c_path)
    end
    ---@type table<string, string>
    local compilers = { C = item.c_path }
    if item.cxx_path and item.cxx_path ~= "" then
      compilers.CXX = item.cxx_path
    end
    table.insert(result, {
      name = name,
      compilers = compilers,
      isScanned = true,
    })
  end

  return result
end

---@param existing cmake.Kit[]
---@param scanned cmake.Kit[]
---@param is_windows boolean
---@return cmake.Kit[]
local function merge_kits(existing, scanned, is_windows)
  ---@type cmake.Kit[]
  local custom_kits = {}
  ---@type table<string, cmake.Kit>
  local custom_by_name = {}
  ---@type table<string, cmake.Kit>
  local scanned_by_name = {}
  ---@type table<string, cmake.Kit>
  local scanned_by_c = {}

  for _, entry in ipairs(existing) do
    if type(entry) == "table" and type(entry.name) == "string" then
      if entry.isScanned == true then
        scanned_by_name[entry.name] = entry
        local existing_c = entry.compilers and entry.compilers.C
        if type(existing_c) == "string" and existing_c ~= "" then
          scanned_by_c[path_key(existing_c, is_windows)] = entry
        end
      else
        table.insert(custom_kits, vim.deepcopy(entry))
        custom_by_name[entry.name] = entry
      end
    end
  end

  ---@type cmake.Kit[]
  local merged = {}
  for _, custom in ipairs(custom_kits) do
    table.insert(merged, custom)
  end

  ---@type table<string, boolean>
  local used_names = {}
  for _, kit in ipairs(merged) do
    used_names[kit.name] = true
  end

  ---@type table<cmake.Kit, boolean>
  local consumed_prev = {}

  for _, fresh in ipairs(scanned) do
    local fresh_c = fresh.compilers and fresh.compilers.C or ""
    local fresh_c_key = fresh_c ~= "" and path_key(fresh_c, is_windows) or ""

    local custom_conflict = custom_by_name[fresh.name]
    local skip = false
    local target_name = fresh.name

    if custom_conflict then
      local custom_c = custom_conflict.compilers and custom_conflict.compilers.C
      if type(custom_c) == "string" and path_key(custom_c, is_windows) == fresh_c_key then
        skip = true
      else
        target_name = string.format("%s (%s)", fresh.name, fresh_c)
      end
    end

    if not skip and not used_names[target_name] then
      local prev = scanned_by_name[fresh.name] or scanned_by_name[target_name]
      if prev and consumed_prev[prev] then
        prev = nil
      end
      if not prev and fresh_c_key ~= "" then
        local by_c = scanned_by_c[fresh_c_key]
        if by_c and not consumed_prev[by_c] then
          prev = by_c
        end
      end

      ---@type cmake.Kit
      local kit
      if prev then
        consumed_prev[prev] = true
        kit = vim.deepcopy(prev)
        kit.name = target_name
        kit.isScanned = true
        kit.compilers = type(kit.compilers) == "table" and kit.compilers or {}
        kit.compilers.C = fresh.compilers.C
        kit.compilers.CXX = fresh.compilers.CXX
      else
        kit = vim.deepcopy(fresh)
        kit.name = target_name
      end

      used_names[kit.name] = true
      table.insert(merged, kit)
    end
  end

  return merged
end

---@param target_path string
---@return cmake.Kit[]? kits
---@return string? err
local function read_existing_kits(target_path)
  if vim.fn.filereadable(target_path) ~= 1 then
    return {}, nil
  end
  local ok_read, lines = pcall(vim.fn.readfile, target_path)
  if not ok_read then
    return nil, "Cannot read existing kits file " .. target_path .. ": " .. tostring(lines)
  end
  local raw = table.concat(lines, "\n"):gsub("^\239\187\191", "")
  if vim.trim(raw) == "" then
    return {}, nil
  end
  local ok_decode, decoded = pcall(vim.json.decode, raw)
  if not ok_decode or type(decoded) ~= "table" or not vim.islist(decoded) then
    return nil, "Refusing to overwrite invalid kits file: " .. target_path
  end
  return decoded, nil
end

---@param a string
---@param b string
---@return boolean
local function compare_json_keys(a, b)
  ---@type table<string, integer>
  local order = { name = 1, compilers = 2 }
  local oa, ob = order[a], order[b]
  if oa and ob then
    return oa < ob
  end
  if oa then
    return true
  end
  if ob then
    return false
  end
  return a < b
end

---@param value cmake.Value|cmake.Kit[]
---@param indent integer
---@return string
local function encode_pretty_json(value, indent)
  if type(value) ~= "table" then
    return vim.json.encode(value)
  end

  local is_empty_dict = getmetatable(value) == EMPTY_DICT_MT
  if is_empty_dict and next(value) == nil then
    return "{}"
  end

  local pad = string.rep("  ", indent)
  local child_pad = string.rep("  ", indent + 1)

  if not is_empty_dict and vim.islist(value) then
    if #value == 0 then
      return "[]"
    end
    local items = {}
    for _, item in ipairs(value) do
      table.insert(items, child_pad .. encode_pretty_json(item, indent + 1))
    end
    return "[\n" .. table.concat(items, ",\n") .. "\n" .. pad .. "]"
  end

  local keys = {}
  for k in pairs(value) do
    if type(k) == "string" then
      table.insert(keys, k)
    end
  end
  if #keys == 0 then
    return "{}"
  end
  table.sort(keys, compare_json_keys)

  local fields = {}
  for _, k in ipairs(keys) do
    local encoded_key = vim.json.encode(k)
    local encoded_val = encode_pretty_json(value[k], indent + 1)
    table.insert(fields, child_pad .. encoded_key .. ": " .. encoded_val)
  end
  return "{\n" .. table.concat(fields, ",\n") .. "\n" .. pad .. "}"
end

---@param target_path string
---@param kits_list cmake.Kit[]
---@return boolean ok
---@return string? err
local function write_kits_atomic(target_path, kits_list)
  local parent = vim.fs.dirname(target_path)
  if parent and parent ~= "" and vim.fn.isdirectory(parent) == 0 then
    local ok_mkdir = pcall(vim.fn.mkdir, parent, "p")
    if not ok_mkdir or vim.fn.isdirectory(parent) == 0 then
      return false, "Cannot create directory for kits file: " .. parent
    end
  end

  local ok_encode, contents = pcall(encode_pretty_json, kits_list, 0)
  if not ok_encode then
    return false, "Cannot encode kits JSON: " .. tostring(contents)
  end
  contents = contents .. "\n"

  local temporary = target_path
    .. "."
    .. tostring(vim.uv.os_getpid())
    .. "."
    .. tostring(vim.uv.hrtime())
    .. ".tmp"

  local file, open_err = io.open(temporary, "wb")
  if not file then
    return false, "Cannot write kits file " .. target_path .. ": " .. tostring(open_err)
  end
  local written, write_err = file:write(contents)
  local closed, close_err = file:close()
  if not written or not closed then
    vim.fn.delete(temporary)
    local detail = tostring(write_err or close_err)
    return false, "Cannot write kits file " .. target_path .. ": " .. detail
  end

  local renamed, rename_err = vim.uv.fs_rename(temporary, target_path)
  if not renamed then
    vim.fn.delete(temporary)
    return false, "Cannot replace kits file " .. target_path .. ": " .. tostring(rename_err)
  end

  return true, nil
end

---@param cmd string[]
---@param on_exit fun(res:cmake.ScanCommandResult)
local function default_run_command(cmd, on_exit)
  local ok = pcall(vim.system, cmd, { text = true, timeout = VERSION_TIMEOUT_MS }, function(res)
    on_exit({
      code = res.code,
      stdout = res.stdout,
      stderr = res.stderr,
    })
  end)
  if not ok then
    on_exit({ code = 1, stdout = "", stderr = "" })
  end
end

---Scan PATH asynchronously for GCC/Clang compiler kits and merge into kits JSON file.
---@param kits_path? string
---@param callback? fun(result:cmake.Result)
---@param opts? cmake.ScanOptions
function scanner.scan_for_kits(kits_path, callback, opts)
  opts = opts or {}
  local is_windows = opts.is_windows
  if is_windows == nil then
    is_windows = osys.iswin32
  end
  local should_notify = opts.notify ~= false
  local run_command = opts.run_command or default_run_command
  local raw_path = opts.path ~= nil and opts.path or (vim.env.PATH or "")

  local target_path, is_default_path = resolve_kits_path(kits_path)
  local candidates = discover_candidates(raw_path, is_windows)

  ---@param probed cmake.ScannerProbed[]
  local function finalize(probed)
    vim.schedule(function()
      local existing, read_err = read_existing_kits(target_path)
      if not existing then
        if should_notify then
          log.error(read_err)
        end
        if type(callback) == "function" then
          callback(Result:new_error(Types.CANNOT_FIND_KITS_FILE, read_err))
        end
        return
      end

      local scanned_kits = build_scanned_kits(probed)
      local merged_kits = merge_kits(existing, scanned_kits, is_windows)

      local ok_write, write_err = write_kits_atomic(target_path, merged_kits)
      if not ok_write then
        if should_notify then
          log.error(write_err)
        end
        if type(callback) == "function" then
          callback(Result:new_error(Types.CANNOT_CREATE_DIRECTORY, write_err))
        end
        return
      end

      local message
      if is_default_path then
        message = string.format(
          "Found %d compiler kit(s) and wrote %s. Set cmake_kits_path = %q in setup() to enable global kits.",
          #scanned_kits,
          target_path,
          target_path
        )
      else
        message =
          string.format("Found %d compiler kit(s) and updated %s.", #scanned_kits, target_path)
      end

      if should_notify then
        log.info(message)
      end
      if type(callback) == "function" then
        callback(Result:new(Types.SUCCESS, merged_kits, message))
      end
    end)
  end

  if #candidates == 0 then
    finalize({})
    return
  end

  ---@type cmake.ScannerProbed[]
  local probed = {}
  local next_index = 1
  local completed = 0
  local in_flight = 0
  local pumping = false
  local total = #candidates

  local function pump()
    if pumping then
      return
    end
    pumping = true
    while next_index <= total and in_flight < MAX_CONCURRENCY do
      local idx = next_index
      next_index = next_index + 1
      in_flight = in_flight + 1
      local candidate = candidates[idx]
      local settled = false

      run_command({ candidate.c_path, "--version" }, function(res)
        if settled then
          return
        end
        settled = true
        in_flight = in_flight - 1

        if res and res.code == 0 then
          local version, is_apple_clang = parse_version_output(res.stdout, res.stderr)
          table.insert(probed, {
            order = candidate.order,
            c_path = candidate.c_path,
            cxx_path = candidate.cxx_path,
            base_name = build_base_name(candidate, is_apple_clang, version),
          })
        end

        completed = completed + 1
        if completed == total then
          finalize(probed)
        else
          pump()
        end
      end)
    end
    pumping = false
  end

  pump()
end

return scanner
