local const = require("cmake-tools.const")
local etlua = require("cmake-tools.quickstart.etlua")
local templates = vim.fs.joinpath(vim.fs.dirname(debug.getinfo(1).source:sub(2)), "templates")
local types = { executable = "exec", library = "lib" }
local languages = { Cpp = "cpp", C = "c" }

---@param template_dir? string
---@return string?
local function normalize_template_dir(template_dir)
  if type(template_dir) ~= "string" or vim.trim(template_dir) == "" then
    return nil
  end
  return vim.fs.normalize(template_dir)
end

---@param kind string
---@param language string
---@param template_name string
---@return string
local function resolve_template_path(kind, language, template_name)
  local filename = template_name .. ".etlua"
  local user_dir = normalize_template_dir(const.cmake_quickstart_template_dir)
  if user_dir then
    local candidate = vim.fs.joinpath(user_dir, kind, language, filename)
    if vim.fn.filereadable(candidate) == 1 then
      return candidate
    end
  end
  return vim.fs.joinpath(templates, kind, language, filename)
end

---@param dir string
---@param options {project_name:string,project_version:string,type:string,language:string}
local function create_project(dir, options)
  local name = options.type == "lib" and options.project_name or "main"
  local files = {
    { path = dir .. "/CMakeLists.txt", template = "CMakeLists.txt" },
    { path = dir .. "/" .. name .. "." .. options.language, template = "main" },
  }
  for _, file in ipairs(files) do
    if vim.uv.fs_lstat(file.path) then
      return vim.notify("QuickStart refused to overwrite " .. file.path, vim.log.levels.WARN)
    end
    local template_path = resolve_template_path(options.type, options.language, file.template)
    local source = table.concat(vim.fn.readfile(template_path, "b"), "\n")
    local compiled, compile_err = etlua.compile(source)
    if not compiled then
      local err_text = tostring(compile_err)
      local msg = ("QuickStart failed to compile %s: %s"):format(template_path, err_text)
      return vim.notify(msg, vim.log.levels.ERROR)
    end
    local ok, rendered = pcall(compiled, options)
    if not ok then
      local err_text = tostring(rendered)
      local msg = ("QuickStart failed to render %s: %s"):format(template_path, err_text)
      return vim.notify(msg, vim.log.levels.ERROR)
    end
    file.content = rendered
  end

  -- A file may have appeared since the checks above. Never truncate it.
  for _, file in ipairs(files) do
    local fd, err = vim.uv.fs_open(file.path, "wx", 420)
    if not fd then
      return vim.notify(tostring(err), vim.log.levels.ERROR)
    end
    local written, write_error = vim.uv.fs_write(fd, file.content, 0)
    vim.uv.fs_close(fd)
    if written ~= #file.content then
      return vim.notify(write_error or ("Incomplete write to " .. file.path), vim.log.levels.ERROR)
    end
  end
end

local function quick_start()
  local cmake = require("cmake-tools")
  local dir, config = vim.uv.cwd(), cmake.get_config()
  local function current()
    return dir == vim.uv.cwd() and config == cmake.get_config()
  end
  if cmake.is_cmake_project() or vim.uv.fs_lstat(dir .. "/CMakeLists.txt") then
    print("Project already contains CMakeLists.txt")
    return
  end
  vim.ui.input(
    { prompt = "Enter the name of the project" },
    vim.schedule_wrap(function(name)
      if not current() or not name or name == "" or name:find("[/\\:]") then
        return
      end
      vim.ui.select(
        { "executable", "library" },
        { prompt = "Select project type" },
        vim.schedule_wrap(function(kind)
          if not current() or not types[kind] then
            return
          end
          vim.ui.select(
            { "C", "Cpp" },
            { prompt = "Select language" },
            vim.schedule_wrap(function(language)
              if current() and languages[language] then
                create_project(dir, {
                  project_name = name,
                  project_version = "0.0.1",
                  type = types[kind],
                  language = languages[language],
                })
              end
            end)
          )
        end)
      )
    end)
  )
end

return { quick_start = quick_start }
