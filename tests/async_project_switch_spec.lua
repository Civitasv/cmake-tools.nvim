describe("asynchronous project isolation", function()
  it("does not publish a completed configure into the newly selected project", function()
    local root = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    for _, name in ipairs({ "a", "b" }) do
      vim.fn.mkdir(dir .. "/" .. name .. "/build", "p")
      vim.fn.writefile(
        { "cmake_minimum_required(VERSION 3.15)" },
        dir .. "/" .. name .. "/CMakeLists.txt"
      )
      vim.fn.writefile({ name }, dir .. "/" .. name .. "/build/compile_commands.json")
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/a"))
    local cmake = require("cmake-tools")
    local utils = require("cmake-tools.utils")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = "build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = {
        action = "copy",
        target = function()
          return vim.fn.getcwd()
        end,
      },
    })
    local execute = utils.execute
    local complete
    utils.execute = function(_, _, _, _, _, _, callback)
      complete = callback
    end
    cmake.generate({ fargs = {} })
    assert.is_function(complete)
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
    local Result = require("cmake-tools.result")
    complete(Result:new(require("cmake-tools.types").SUCCESS))
    utils.execute = execute
    local published = vim.fn.filereadable(dir .. "/b/compile_commands.json")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
    assert.equals(0, published, "RED: configure completion crossed project boundary")
  end)
end)
