describe("native Windows CMake workflow", function()
  local root = vim.fn.getcwd()
  local dir
  local cmake

  local function await(start)
    local result
    start(function(value)
      result = value
    end)
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok(), result.message)
  end

  before_each(function()
    assert.equals(1, vim.fn.has("win32"))
    dir = vim.fs.normalize(vim.fn.tempname()) .. " project with spaces"
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "CMakeLists.txt", "main.c" }) do
      local lines = vim.fn.readfile(root .. "/tests/fixtures/basic/" .. name)
      vim.fn.writefile(lines, dir .. "/" .. name)
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build dir",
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
    vim.cmd("silent! cclose")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("configures, builds, runs, discovers tests, installs and cleans paths with spaces", function()
    await(function(done)
      cmake.build({ target = "app" }, done)
    end)
    local config = cmake.get_config()
    config.launch_target = "app"
    local result = config:get_launch_target()
    assert.is_true(result:is_ok(), result.message)
    assert.equals(dir .. "/build dir/app.exe", vim.fs.normalize(result.data))
    assert.equals(1, vim.fn.filereadable(dir .. "/compile_commands.json"))
    await(function(done)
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
    assert.is_true(vim.wait(10000, function()
      return tests ~= nil
    end, 20))
    assert.equals("app_runs", tests[1].name)
    await(function(done)
      cmake.install({ fargs = { "--prefix", dir .. "/install" } }, done)
    end)
    assert.equals(1, vim.fn.filereadable(dir .. "/install/bin/app.exe"))
    await(cmake.clean)
    assert.equals(0, vim.fn.filereadable(result.data))
  end)

  it("builds the synthetic all target with the default Visual Studio generator", function()
    local old_generator = vim.env.CMAKE_GENERATOR
    vim.env.CMAKE_GENERATOR = nil
    local old_select = vim.ui.select
    local ok, err = pcall(function()
      cmake.setup({
        cmake_use_preset = false,
        cmake_build_directory = dir .. "/vs-build",
        cmake_generate_options = {},
        cmake_compile_commands_options = { action = "none" },
        cmake_regenerate_on_save = false,
        cmake_virtual_text_support = false,
        cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
        cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
        cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
      })
      await(function(done)
        cmake.generate({ fargs = {} }, done)
      end)
      local config = cmake.get_config()
      local generator = config:get_generator_name()
      assert.is_truthy(
        generator and vim.startswith(generator, "Visual Studio "),
        "expected Visual Studio generator, got: " .. tostring(generator)
      )
      assert.equals("ALL_BUILD", config:default_build_target())

      vim.ui.select = function(items, _, choose)
        for index, item in ipairs(items) do
          if item == "all" then
            return choose(item, index)
          end
        end
        error("all choice missing")
      end
      await(function(done)
        cmake.select_build_target(false, done)
      end)
      assert.same({ "all" }, cmake.get_build_target())
      assert.is_true(config:check_build_target():is_ok())
      assert.is_nil(cmake.get_build_target_path())

      await(function(done)
        cmake.build({}, done)
      end)
      config.launch_target = "app"
      local built = config:get_launch_target()
      assert.is_true(built:is_ok(), built.message)
      assert.equals(1, vim.fn.filereadable(built.data))
    end)
    vim.ui.select = old_select
    vim.env.CMAKE_GENERATOR = old_generator
    assert.is_true(ok, err)
  end)
end)
