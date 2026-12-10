describe("asynchronous workflow continuation", function()
  local root
  local dir
  local cmake
  local utils
  local execute
  local pending
  local launches

  before_each(function()
    root = vim.fn.getcwd()
    dir = vim.fn.tempname()
    for _, name in ipairs({ "a", "b" }) do
      vim.fn.mkdir(dir .. "/" .. name .. "/build", "p")
      vim.fn.writefile(
        { "cmake_minimum_required(VERSION 3.15)", "project(fixture NONE)" },
        dir .. "/" .. name .. "/CMakeLists.txt"
      )
      vim.fn.writefile({ name }, dir .. "/" .. name .. "/build/compile_commands.json")
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/a"))
    cmake = require("cmake-tools")
    utils = require("cmake-tools.utils")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = "build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = {
        action = "copy",
        target = function()
          return dir .. "/b"
        end,
      },
    })
    execute = utils.execute
    launches = 0
    pending = nil
    utils.execute = function(_, _, _, _, _, _, callback)
      launches = launches + 1
      pending = callback
    end
  end)

  after_each(function()
    utils.execute = execute
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  local function success()
    return require("cmake-tools.result"):new(require("cmake-tools.types").SUCCESS)
  end

  it("does not publish a configure reply after the source root changes in place", function()
    local completed
    cmake.generate({ fargs = {} }, function(result)
      completed = result
    end)
    assert.is_function(pending)
    cmake.get_config().cwd = dir .. "/b"
    pending(success())
    assert.is_not_nil(completed)
    assert.equals(0, vim.fn.filereadable(dir .. "/b/compile_commands.json"))
  end)

  it("finishes an obsolete auto-configure build without starting another project task", function()
    local results = {}
    cmake.build({ target = "app" }, function(result)
      table.insert(results, result)
    end)
    assert.is_function(pending)
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
    pending(success())
    assert.equals(1, launches)
    assert.equals(1, #results)
    assert.is_false(results[1]:is_ok())
  end)
end)
