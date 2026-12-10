describe("automatic configure and run contract", function()
  it("runs the selected target after configuring a fresh build directory", function()
    local root = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "CMakeLists.txt", "main.c" }) do
      local lines = vim.fn.readfile(root .. "/tests/fixtures/basic/" .. name)
      vim.fn.writefile(lines, dir .. "/" .. name)
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = { "-G", "Ninja" },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "none" },
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
    })
    cmake.get_config().launch_target = "app"
    local result
    cmake.run({}, function(value)
      result = value
    end)
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok(), result.message)
    local binary = vim.fn.has("win32") == 1 and "app.exe" or "app"
    local built = vim.fn.filereadable(dir .. "/build/" .. binary)
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
    assert.equals(1, built, "RED: selected target not built after configure")
  end)
end)
