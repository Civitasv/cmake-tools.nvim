local osys = require("cmake-tools.osys")

---@class Path
---@field filename string
---@field sep string
---@field _cwd string
---@operator div(string|Path):Path
---@operator concat(string):string
local Path = {}
Path.__index = Path

Path.sep = osys.iswin32 and "\\" or "/"

local function normalize_separators(value)
  if osys.iswin32 then
    return (value:gsub("/", "\\"))
  end
  return (value:gsub("\\", "/"))
end

local function is_root_only(path)
  if path == "/" or path == "\\" then
    return true
  end
  if osys.iswin32 and path:match("^%a:\\$") then
    return true
  end
  return false
end

local function clean_join(parts)
  local raw = {}
  for _, part in ipairs(parts) do
    local s = type(part) == "table" and part.filename or tostring(part)
    if s ~= "" then
      table.insert(raw, normalize_separators(s))
    end
  end
  if #raw == 0 then
    return ""
  end

  local joined = raw[1]
  for i = 2, #raw do
    local next_part = raw[i]
    local prev_ends_sep = joined:sub(-1) == Path.sep
    local next_starts_sep = next_part:sub(1, 1) == Path.sep
    if prev_ends_sep and next_starts_sep then
      joined = joined .. next_part:sub(2)
    elseif prev_ends_sep or next_starts_sep then
      joined = joined .. next_part
    else
      joined = joined .. Path.sep .. next_part
    end
  end

  local prefix = ""
  if osys.iswin32 and joined:sub(1, 2) == "\\\\" then
    prefix = "\\\\"
    joined = joined:sub(3)
  elseif joined:sub(1, 1) == Path.sep then
    prefix = Path.sep
    joined = joined:sub(2)
  end

  local collapsed = joined:gsub(Path.sep .. "+", Path.sep)
  local result = prefix .. collapsed
  if #result > 1 and result:sub(-1) == Path.sep and not is_root_only(result) then
    result = result:sub(1, -2)
  end
  return result
end

---@param ... string|Path
---@return Path
function Path:new(...)
  local filename = clean_join({ ... })
  return setmetatable({ filename = filename, _cwd = vim.uv.cwd() or "" }, self)
end

function Path:__tostring()
  return self.filename
end

function Path.__concat(lhs, rhs)
  return tostring(lhs) .. tostring(rhs)
end

function Path.__div(lhs, rhs)
  return Path:new(lhs, rhs)
end

function Path.__eq(lhs, rhs)
  return tostring(lhs) == tostring(rhs)
end

---@return boolean
function Path:exists()
  if self.filename == "" then
    return false
  end
  return vim.uv.fs_stat(self.filename) ~= nil
end

---@return boolean
function Path:is_file()
  if self.filename == "" then
    return false
  end
  local stat = vim.uv.fs_stat(self.filename)
  return stat ~= nil and stat.type == "file"
end

---@return boolean
function Path:is_dir()
  if self.filename == "" then
    return false
  end
  local stat = vim.uv.fs_stat(self.filename)
  return stat ~= nil and stat.type == "directory"
end

---@return boolean
function Path:is_absolute()
  local p = self.filename
  if osys.iswin32 then
    return p:match("^%a:[/\\]") ~= nil or p:sub(1, 2) == "\\\\" or p:sub(1, 1) == "/"
  end
  return p:sub(1, 1) == "/"
end

---@return string
function Path:absolute()
  local raw = self.filename
  if not self:is_absolute() then
    local cwd = self._cwd
    if raw == "" then
      raw = cwd
    else
      raw = clean_join({ cwd, raw })
    end
  end

  local prefix = ""
  local rest = raw
  if osys.iswin32 then
    local unc = rest:match("^(\\\\[^\\]+\\[^\\]+)")
    if unc then
      prefix = unc .. "\\"
      rest = rest:sub(#unc + 1)
    elseif rest:match("^%a:\\") then
      prefix = rest:sub(1, 3)
      rest = rest:sub(4)
    elseif rest:sub(1, 1) == "\\" then
      prefix = "\\"
      rest = rest:sub(2)
    end
  elseif rest:sub(1, 1) == "/" then
    prefix = "/"
    rest = rest:sub(2)
  end

  local segments = {}
  for seg in rest:gmatch("[^" .. Path.sep .. "]+") do
    if seg == ".." then
      if #segments > 0 and segments[#segments] ~= ".." then
        table.remove(segments)
      elseif prefix == "" then
        table.insert(segments, "..")
      end
    elseif seg ~= "." and seg ~= "" then
      table.insert(segments, seg)
    end
  end

  local out = prefix .. table.concat(segments, Path.sep)
  if out == "" then
    return "."
  end
  return out
end

---@return Path
function Path:parent()
  local p = self.filename
  if p == "" or is_root_only(p) then
    return Path:new(p)
  end

  local idx = p:match("^.*()" .. Path.sep)
  if not idx then
    return Path:new(".")
  end
  if idx == 1 then
    return Path:new(Path.sep)
  end
  local head = p:sub(1, idx - 1)
  if osys.iswin32 and head:match("^%a:$") then
    return Path:new(head .. "\\")
  end
  return Path:new(head)
end

---@param ... string|Path
---@return Path
function Path:joinpath(...)
  return Path:new(self, ...)
end

---@return string
function Path:expand()
  return vim.fn.expand(self.filename)
end

---Use one comparison policy for editor paths and the source index.
---@param filename string
---@return string
function Path.key(filename)
  local key = filename:gsub("\\", "/"):gsub("/+$", "")
  return osys.iswin32 and key:lower() or key
end

---@param cwd? string
---@return string
function Path:make_relative(cwd)
  local base = Path:new(cwd or self._cwd).filename
  local prefix = base:sub(-1) == Path.sep and base or base .. Path.sep
  if self.filename == base then
    self.filename = "."
  elseif vim.startswith(self.filename, prefix) then
    self.filename = self.filename:sub(#prefix + 1)
  end
  return self.filename
end

---@param cwd? string
---@return string
function Path:normalize(cwd)
  self:make_relative(cwd)
  local home = Path:new(vim.uv.os_homedir() or vim.fn.expand("~")).filename .. Path.sep
  if vim.startswith(self.filename, home) then
    self.filename = "~" .. Path.sep .. self.filename:sub(#home + 1)
  end
  -- Preserve the mutated display name while simplifying dot segments
  -- in the return value, as in the v1 Path API.
  if
    self.filename:find(".." .. Path.sep, 1, true) or self.filename:find(Path.sep .. "..", 1, true)
  then
    if self:is_absolute() then
      return self:absolute()
    end
    local parts = {}
    for part in self.filename:gmatch("[^" .. Path.sep .. "]+") do
      if part == ".." then
        if #parts > 0 then
          table.remove(parts)
        end
      elseif part ~= "." then
        table.insert(parts, part)
      end
    end
    return table.concat(parts, Path.sep)
  end
  return (self.filename:gsub(Path.sep .. "%." .. Path.sep, Path.sep))
end

---@return string[]
function Path:parents()
  local out = {}
  local path = Path:new(self:absolute())
  while true do
    local parent = path:parent()
    if parent == path then
      break
    end
    table.insert(out, parent.filename)
    path = parent
  end
  return out
end

---@param text string
---@param flag string
---@param mode? integer
function Path:write(text, flag, mode)
  local fd = assert(vim.uv.fs_open(self.filename, flag, mode or 438))
  local count, err = vim.uv.fs_write(fd, text, -1)
  assert(vim.uv.fs_close(fd))
  assert(count == #text, err or "Incomplete write")
end

---@return string[]
function Path:readlines()
  return vim.split((self:read():gsub("\r", "")), "\n", { plain = true })
end

---@param opts? { parents?: boolean }
---@return boolean
function Path:mkdir(opts)
  opts = opts or {}
  if self:is_dir() then
    return true
  end
  local flags = opts.parents and "p" or ""
  local ok, res = pcall(vim.fn.mkdir, self.filename, flags)
  return ok and res == 1
end

---@return boolean
function Path:touch()
  if self:is_file() then
    return true
  end
  local file = io.open(self.filename, "wb")
  if not file then
    return false
  end
  file:close()
  return true
end

---@return string
function Path:read()
  local file, err = io.open(self.filename, "rb")
  if not file then
    error(err or ("Cannot read file: " .. self.filename))
  end
  local content = file:read("*a")
  file:close()
  return content
end

---@return boolean?, string?
function Path:rm()
  return os.remove(self.filename)
end

return Path
