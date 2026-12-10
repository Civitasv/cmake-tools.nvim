describe("real cross toolchain kit workflow", function()
  it("configures and builds an ARM library using a selected CMake kit", function()
    local root = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({
      "cmake_minimum_required(VERSION 3.15)",
      "project(cross_fixture LANGUAGES C)",
      "add_library(fixture STATIC fixture.c)",
      'file(WRITE "${CMAKE_BINARY_DIR}/cross.txt" "${CMAKE_CROSSCOMPILING}")',
    }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({ "int fixture(void) { return 42; }" }, dir .. "/fixture.c")
    vim.fn.writefile({
      "set(CMAKE_SYSTEM_NAME Linux)",
      "set(CMAKE_SYSTEM_PROCESSOR arm)",
      "set(CMAKE_C_COMPILER arm-linux-gnueabihf-gcc)",
    }, dir .. "/toolchain.cmake")
    vim.fn.writefile(
      {
        vim.json.encode({
          { name = "arm", generator = "Ninja", toolchainFile = dir .. "/toolchain.cmake" },
        }),
      },
      dir .. "/CMakeKits.json"
    )
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "none" },
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
    })
    cmake.get_config().kit = "arm"
    local result
    cmake.build({ target = "fixture" }, function(value)
      result = value
    end)
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok(), result.message)
    assert.same({ "TRUE" }, vim.fn.readfile(dir .. "/build/cross.txt"))
    local header =
      vim.fn.system({ "arm-linux-gnueabihf-readelf", "-h", dir .. "/build/libfixture.a" })
    assert.equals(0, vim.v.shell_error, header)
    assert.is_truthy(header:match("Machine:%s+ARM"))
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)
end)
