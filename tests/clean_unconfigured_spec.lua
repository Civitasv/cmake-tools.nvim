describe("clean callback contract", function()
  it("completes exactly once for a project with no build cache", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
    cmake.get_config().cwd = dir
    local result
    local count = 0
    cmake.clean(function(value)
      count = count + 1
      result = value
    end)
    vim.fn.delete(dir, "rf")
    assert.equals(1, count, "RED: no-op clean must complete")
    assert.is_true(result:is_ok())
  end)
end)
