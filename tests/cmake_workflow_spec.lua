describe("real CMake project workflow", function()
  local root = vim.fn.getcwd()
  local dir
  local cmake

  local function await_result(start)
    local result
    start(function(value)
      result = value
    end)
    assert.is_true(
      vim.wait(30000, function()
        return result ~= nil
      end, 20),
      "CMake callback timed out"
    )
    assert.is_true(result:is_ok(), result.message)
    return result
  end

  before_each(function()
    for _, tool in ipairs({ "cmake", "ctest", "ninja" }) do
      assert.equals(1, vim.fn.executable(tool), tool .. " is required")
    end
    dir = vim.fn.tempname() .. " project"
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "CMakeLists.txt", "main.c" }) do
      vim.fn.writefile(
        vim.fn.readfile(root .. "/tests/fixtures/basic/" .. name),
        dir .. "/" .. name
      )
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = { "-G", "Ninja", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" },
      cmake_compile_commands_options = { action = "copy", target = dir },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
    })
  end)

  after_each(function()
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("configures on first build, discovers targets, runs, tests, installs and cleans", function()
    await_result(function(done)
      cmake.build({ target = "app" }, done)
    end)
    assert.equals(1, vim.fn.filereadable(dir .. "/build/CMakeCache.txt"))
    assert.equals(1, vim.fn.filereadable(dir .. "/compile_commands.json"))
    local model = cmake.get_model_info()
    assert.equals("EXECUTABLE", model.app.type)
    assert.is_not_nil(model.app.sources[1])
    local config = cmake.get_config()
    config.launch_target = "app"
    local artifact = config:get_launch_target()
    assert.is_true(artifact:is_ok(), artifact.message)
    assert.equals(1, vim.fn.filereadable(artifact.data))

    await_result(function(done)
      cmake.run({ target = "app" }, done)
    end)
    local tests
    require("cmake-tools.test.ctest").list_all_tests(
      config:build_directory_path(),
      nil,
      function(value)
        tests = value
      end
    )
    assert.is_true(
      vim.wait(30000, function()
        return tests ~= nil
      end, 20),
      "CTest discovery timed out"
    )
    assert.equals("app_runs", tests[1].name)
    table.sort(tests[1].labels)
    assert.same({ "smoke", "unit" }, tests[1].labels)

    await_result(function(done)
      cmake.install({ fargs = { "--prefix", dir .. "/install" } }, done)
    end)
    local binary = vim.fn.has("win32") == 1 and "app.exe" or "app"
    assert.equals(1, vim.fn.filereadable(dir .. "/install/bin/" .. binary))
    await_result(function(done)
      cmake.clean(done)
    end)
    assert.equals(0, vim.fn.filereadable(artifact.data))
  end)
end)
