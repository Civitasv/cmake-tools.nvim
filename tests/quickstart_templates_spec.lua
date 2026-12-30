describe("QuickStart custom template overrides", function()
  local root = vim.fn.getcwd()
  local dir
  local template_dir
  local home_template_dir
  local input
  local select
  local notify

  ---@param project_name string
  ---@param kind string
  ---@param language string
  local function run_quickstart(project_name, kind, language)
    vim.ui.input = function(_, choose)
      choose(project_name)
    end
    vim.ui.select = function(items, opts, choose)
      local wanted = opts.prompt == "Select project type" and kind or language
      for index, item in ipairs(items) do
        if item == wanted then
          return choose(item, index)
        end
      end
      error("QuickStart choice missing: " .. wanted)
    end
    require("cmake-tools.quickstart").quick_start({})
  end

  ---@param base string
  ---@param kind string
  ---@param language string
  ---@param filename string
  ---@param lines string[]
  local function write_template(base, kind, language, filename, lines)
    local parent = vim.fs.joinpath(base, kind, language)
    vim.fn.mkdir(parent, "p")
    vim.fn.writefile(lines, vim.fs.joinpath(parent, filename))
  end

  before_each(function()
    dir = vim.fn.tempname()
    template_dir = vim.fn.tempname()
    home_template_dir = nil
    vim.fn.mkdir(dir, "p")
    vim.fn.mkdir(template_dir, "p")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    input = vim.ui.input
    select = vim.ui.select
    notify = vim.notify
  end)

  after_each(function()
    vim.ui.input = input
    vim.ui.select = select
    vim.notify = notify
    require("cmake-tools").setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
    vim.fn.delete(template_dir, "rf")
    if home_template_dir then
      vim.fn.delete(home_template_dir, "rf")
    end
  end)

  it("overrides a single template file and falls back to built-in templates for others", function()
    write_template(template_dir, "exec", "cpp", "CMakeLists.txt.etlua", {
      "cmake_minimum_required(VERSION 3.16)",
      "project(<%= project_name %> VERSION <%= project_version %> LANGUAGES CXX)",
      "set(CMAKE_CXX_STANDARD 20)",
      "add_executable(${PROJECT_NAME} main.cpp)",
    })

    require("cmake-tools").setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_quickstart_template_dir = template_dir,
    })

    run_quickstart("custom_app", "executable", "Cpp")
    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/main.cpp") == 1
    end, 20))

    local cmake_content = table.concat(vim.fn.readfile(dir .. "/CMakeLists.txt"), "\n")
    local main_content = table.concat(vim.fn.readfile(dir .. "/main.cpp"), "\n")
    local expected_project = "project(custom_app VERSION 0.0.1 LANGUAGES CXX)"

    assert.is_truthy(cmake_content:find("set(CMAKE_CXX_STANDARD 20)", 1, true))
    assert.is_truthy(cmake_content:find(expected_project, 1, true))
    assert.is_truthy(main_content:find('std::cout << "Hello, from custom_app!\\n";', 1, true))

    local output = vim.fn.system({ "cmake", "-S", dir, "-B", dir .. "/build", "-G", "Ninja" })
    assert.equals(0, vim.v.shell_error, output)
    output = vim.fn.system({ "cmake", "--build", dir .. "/build" })
    assert.equals(0, vim.v.shell_error, output)
  end)

  it("overrides multiple template files in the same project type and language", function()
    write_template(template_dir, "exec", "cpp", "CMakeLists.txt.etlua", {
      "# custom cmake for <%= project_name %>",
      "cmake_minimum_required(VERSION 3.15)",
      "project(<%= project_name %> LANGUAGES CXX)",
      "add_executable(${PROJECT_NAME} main.cpp)",
    })
    write_template(template_dir, "exec", "cpp", "main.etlua", {
      "#include <cstdio>",
      "int main() {",
      '  std::puts("custom:<%= project_name %>:<%= type %>:<%= language %>");',
      "  return 0;",
      "}",
    })

    require("cmake-tools").setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_quickstart_template_dir = template_dir,
    })

    run_quickstart("multi_override", "executable", "Cpp")
    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/main.cpp") == 1
    end, 20))

    local cmake_content = table.concat(vim.fn.readfile(dir .. "/CMakeLists.txt"), "\n")
    local main_content = table.concat(vim.fn.readfile(dir .. "/main.cpp"), "\n")

    assert.is_truthy(cmake_content:find("# custom cmake for multi_override", 1, true))
    assert.is_truthy(main_content:find('std::puts("custom:multi_override:exec:cpp");', 1, true))
  end)

  it("supports overriding library templates while falling back per file", function()
    write_template(template_dir, "lib", "c", "CMakeLists.txt.etlua", {
      "# custom c library <%= project_name %>",
      "cmake_minimum_required(VERSION 3.15)",
      "project(<%= project_name %> LANGUAGES C)",
      "add_library(${PROJECT_NAME} STATIC <%= project_name %>.c)",
    })

    require("cmake-tools").setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_quickstart_template_dir = template_dir,
    })

    run_quickstart("mylib", "library", "C")
    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/mylib.c") == 1
    end, 20))

    local cmake_content = table.concat(vim.fn.readfile(dir .. "/CMakeLists.txt"), "\n")
    local lib_content = table.concat(vim.fn.readfile(dir .. "/mylib.c"), "\n")

    assert.is_truthy(cmake_content:find("# custom c library mylib", 1, true))
    assert.is_truthy(cmake_content:find("add_library(${PROJECT_NAME} STATIC mylib.c)", 1, true))
    assert.is_truthy(lib_content:find('printf("Hello, from mylib!\\n");', 1, true))
  end)

  it("expands tilde and trailing separators in cmake_quickstart_template_dir", function()
    local home = vim.fs.normalize("~")
    local unique = "cmake-tools-qs-templates-" .. tostring(vim.uv.hrtime())
    home_template_dir = vim.fs.joinpath(home, unique)
    write_template(home_template_dir, "exec", "cpp", "CMakeLists.txt.etlua", {
      "# tilde template for <%= project_name %>",
      "cmake_minimum_required(VERSION 3.15)",
      "project(<%= project_name %> LANGUAGES CXX)",
      "add_executable(${PROJECT_NAME} main.cpp)",
    })

    require("cmake-tools").setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_quickstart_template_dir = "~/" .. unique .. "/",
    })

    run_quickstart("tilde_app", "executable", "Cpp")
    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/main.cpp") == 1
    end, 20))

    local cmake_content = table.concat(vim.fn.readfile(dir .. "/CMakeLists.txt"), "\n")
    local main_content = table.concat(vim.fn.readfile(dir .. "/main.cpp"), "\n")

    assert.is_truthy(cmake_content:find("# tilde template for tilde_app", 1, true))
    assert.is_truthy(main_content:find('std::cout << "Hello, from tilde_app!\\n";', 1, true))
  end)

  it("falls back smoothly when template dir is nil, empty, or missing", function()
    local cases = {
      { name = "nil_case", value = nil },
      { name = "empty_case", value = "" },
      { name = "missing_case", value = vim.fs.joinpath(template_dir, "does-not-exist") },
    }

    for _, case in ipairs(cases) do
      local project_dir = vim.fs.joinpath(dir, case.name)
      vim.fn.mkdir(project_dir, "p")
      vim.cmd("cd " .. vim.fn.fnameescape(project_dir))

      local notifications = {}
      vim.notify = function(msg, level)
        table.insert(notifications, { msg = msg, level = level })
      end

      require("cmake-tools").setup({
        cmake_regenerate_on_save = false,
        cmake_virtual_text_support = false,
        cmake_quickstart_template_dir = case.value,
      })

      run_quickstart(case.name, "executable", "Cpp")
      assert.is_true(vim.wait(5000, function()
        return vim.fn.filereadable(project_dir .. "/main.cpp") == 1
      end, 20))

      local cmake_content = table.concat(vim.fn.readfile(project_dir .. "/CMakeLists.txt"), "\n")
      assert.is_truthy(cmake_content:find('set(PROJECT_NAME "' .. case.name .. '")', 1, true))
      assert.same({}, notifications)
    end
  end)

  it("clears cmake_quickstart_template_dir on repeated setup without the option", function()
    write_template(template_dir, "exec", "cpp", "CMakeLists.txt.etlua", {
      "# should not be used after reset",
    })

    local cmake = require("cmake-tools")
    local const = require("cmake-tools.const")
    cmake.setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_quickstart_template_dir = template_dir,
    })
    assert.equals(template_dir, const.cmake_quickstart_template_dir)

    cmake.setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
    assert.is_nil(const.cmake_quickstart_template_dir)

    run_quickstart("reset_app", "executable", "Cpp")
    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/main.cpp") == 1
    end, 20))

    local cmake_content = table.concat(vim.fn.readfile(dir .. "/CMakeLists.txt"), "\n")
    assert.is_nil(cmake_content:find("# should not be used after reset", 1, true))
    assert.is_truthy(cmake_content:find('set(PROJECT_NAME "reset_app")', 1, true))
  end)

  it("preserves existing destination files when custom templates are configured", function()
    write_template(template_dir, "exec", "cpp", "CMakeLists.txt.etlua", {
      "# custom cmake",
    })
    vim.fn.writefile({ "// existing source" }, dir .. "/main.cpp")

    local notifications = {}
    vim.notify = function(msg, level)
      table.insert(notifications, { msg = msg, level = level })
    end

    require("cmake-tools").setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_quickstart_template_dir = template_dir,
    })

    run_quickstart("keep_existing", "executable", "Cpp")
    assert.is_true(vim.wait(5000, function()
      return #notifications > 0
    end, 20))

    assert.equals(vim.log.levels.WARN, notifications[1].level)
    assert.same({ "// existing source" }, vim.fn.readfile(dir .. "/main.cpp"))
    assert.equals(0, vim.fn.filereadable(dir .. "/CMakeLists.txt"))
  end)

  it("reports an error and writes no files when a custom template fails to compile", function()
    write_template(template_dir, "exec", "cpp", "CMakeLists.txt.etlua", {
      "<%= unclosed",
    })

    local notifications = {}
    vim.notify = function(msg, level)
      table.insert(notifications, { msg = msg, level = level })
    end

    require("cmake-tools").setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_quickstart_template_dir = template_dir,
    })

    run_quickstart("broken_tpl", "executable", "Cpp")
    assert.is_true(vim.wait(5000, function()
      return #notifications > 0
    end, 20))

    assert.equals(vim.log.levels.ERROR, notifications[1].level)
    assert.same({}, vim.fn.readdir(dir))
  end)
end)
