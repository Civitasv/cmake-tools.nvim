local etlua = require("cmake-tools.quickstart.etlua")
local templates = vim.fs.dirname(debug.getinfo(1).source:sub(2)) .. "/templates/"
local types = { executable = "exec", library = "lib" }
local languages = { Cpp = "cpp", C = "c" }

---@param dir string
---@param options {project_name:string,project_version:string,type:string,language:string}
local function create_project(dir, options)
  local base = templates .. options.type .. "/" .. options.language .. "/"
  local name = options.type == "lib" and options.project_name or "main"
  local files = {
    { path = dir .. "/CMakeLists.txt", template = "CMakeLists.txt" },
    { path = dir .. "/" .. name .. "." .. options.language, template = "main" },
  }
  for _, file in ipairs(files) do
    if vim.uv.fs_lstat(file.path) then
      return vim.notify("QuickStart refused to overwrite " .. file.path, vim.log.levels.WARN)
    end
    local source = table.concat(vim.fn.readfile(base .. file.template .. ".etlua", "b"), "\n")
    file.content = etlua.compile(source)(options)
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
