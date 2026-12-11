describe("Windows path contracts", function()
  local root = vim.fn.getcwd()
  local dir
  local cmake

  before_each(function()
    assert.equals(1, vim.fn.has("win32"))
    dir = vim.fn.tempname() .. " project"
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({
      "cmake_minimum_required(VERSION 3.15)",
      "project(fixture NONE)",
    }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({ "int main(void) { return 0; }" }, dir .. "/main.c")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
  end)

  after_each(function()
    vim.cmd("enew!")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("matches current source paths across slash representations", function()
    local config = cmake.get_config()
    local Result = require("cmake-tools.result")
    local Types = require("cmake-tools.types")
    config.launch_targets_with_sources = function()
      return Result:new(Types.SUCCESS, {
        sources = {
          {
            path = config.cwd:gsub("/", "\\") .. "/main.c",
            name = "app",
            display_name = "app (executable)",
          },
        },
      })
    end
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))
    local target
    local previous = cmake.run
    cmake.run = function(opt)
      target = opt.target
    end
    local ok, err = pcall(cmake.run_current_file, { fargs = {} })
    cmake.run = previous
    assert.is_true(ok, err)
    assert.equals("app", target, "RED: Windows mixed source separators")
  end)

  it("creates a save autocommand with a Windows project directory", function()
    local const = require("cmake-tools.const")
    local picker = require("cmake-tools.file_picker")
    local old = picker.get_cmake_files
    local enabled = const.cmake_regenerate_on_save
    const.cmake_regenerate_on_save = true
    picker.get_cmake_files = function()
      return { "CMakeLists.txt" }
    end
    local ok, err = pcall(cmake.create_regenerate_on_save_autocmd)
    picker.get_cmake_files = old
    const.cmake_regenerate_on_save = enabled
    assert.is_true(ok, "RED: Windows autocmd path must be valid: " .. tostring(err))
    assert.is_true(#vim.api.nvim_get_autocmds({ group = "cmaketools", event = "BufWritePre" }) > 0)
  end)
end)
