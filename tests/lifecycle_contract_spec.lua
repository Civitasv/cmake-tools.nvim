describe("project lifecycle and user settings", function()
  local root = vim.fn.getcwd()
  local dir
  local cmake
  local select_before
  local generate_before

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/a", "p")
    vim.fn.mkdir(dir .. "/b", "p")
    for _, name in ipairs({ "a", "b" }) do
      vim.fn.writefile(
        { "cmake_minimum_required(VERSION 3.15)" },
        dir .. "/" .. name .. "/CMakeLists.txt"
      )
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/a"))
    cmake = require("cmake-tools")
    select_before = vim.ui.select
    generate_before = cmake.generate
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = "out",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_generate_options = { "-DFIRST=1", "-DSECOND=2" },
      cmake_build_options = { "--parallel", "2" },
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
    })
  end)

  after_each(function()
    vim.ui.select = select_before
    cmake.generate = generate_before
    local window = require("cmake-tools.window")
    if window.is_open() then
      window.close_menu()
    end
    vim.cmd("enew!")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("isolates selections when changing project directory and emits enter events", function()
    local events = {}
    local id = vim.api.nvim_create_autocmd("User", {
      pattern = "CMakeToolsEnterProject",
      callback = function()
        table.insert(events, cmake.get_config().cwd)
      end,
    })
    cmake.get_config().launch_target = "first"
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
    assert.is_nil(cmake.get_launch_target())
    cmake.get_config().launch_target = "second"
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/a"))
    assert.equals("first", cmake.get_launch_target())
    vim.api.nvim_del_autocmd(id)
    assert.same(
      { vim.fs.normalize(dir .. "/b"), vim.fs.normalize(dir .. "/a") },
      vim.tbl_map(vim.fs.normalize, events)
    )
  end)

  it("retains setup arguments and ignores unchanged settings on session restore", function()
    assert.same({ "-DFIRST=1", "-DSECOND=2" }, cmake.get_generate_options())
    assert.same({ "--parallel", "2" }, cmake.get_build_options())
    local session = require("cmake-tools.session")
    local config = cmake.get_config()
    session.save(config.cwd, config)
    local saved = session.load(config.cwd)
    assert.is_nil(saved.base_settings)
  end)

  it("persists edits from the base settings popup without dropping the first option", function()
    local config = cmake.get_config()
    cmake.settings()
    local window = require("cmake-tools.window")
    assert.is_true(window.is_open())
    local settings = vim.deepcopy(config.base_settings)
    settings.generate_options = { "-DNEW=1", "-DOTHER=2" }
    local content = vim.split("return " .. vim.inspect(settings), "\n", { plain = true })
    vim.api.nvim_buf_set_lines(window.bufh, 0, -1, false, content)
    vim.cmd("write")
    assert.same(settings.generate_options, cmake.get_generate_options())
    window.close_menu()
  end)

  it("keeps build type unchanged when selection is cancelled", function()
    local Types = require("cmake-tools.types")
    cmake.get_config().build_type = "Debug"
    vim.ui.select = function(_, _, choose)
      choose(nil, nil)
    end
    local result
    cmake.select_build_type(function(value)
      result = value
    end)
    assert.is_true(vim.wait(5000, function()
      return result ~= nil
    end, 20))
    assert.equals(Types.NOT_SELECT_BUILD_TYPE, result.code)
    assert.equals("Debug", cmake.get_build_type())
  end)

  it("selects a kit and variant through the public picker", function()
    vim.fn.writefile({ '[{"name":"local","generator":"Ninja"}]' }, dir .. "/a/CMakeKits.json")
    local result
    vim.ui.select = function(items, _, choose)
      choose(items[1], 1)
    end
    cmake.select_kit(function(value)
      result = value
    end)
    assert.is_true(vim.wait(5000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok())
    assert.equals("local", cmake.get_kit())
    result = nil
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item.short == "Release" then
          return choose(item, index)
        end
      end
    end
    cmake.select_build_type(function(value)
      result = value
    end)
    assert.is_true(vim.wait(5000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok())
    assert.equals("Release", cmake.get_build_type())
  end)

  it("changes build directory and invokes configure", function()
    local calls = 0
    cmake.generate = function()
      calls = calls + 1
    end
    cmake.select_build_dir({ args = dir .. "/custom build" })
    assert.equals(
      vim.fs.normalize(dir .. "/custom build"),
      vim.fs.normalize(cmake.get_config():build_directory_path())
    )
    assert.equals(1, calls)
  end)

  it("dispatches show, close and stop to the configured executor and runner", function()
    local utils = require("cmake-tools.utils")
    local old = {}
    local calls = {}
    for _, name in ipairs({
      "show_executor",
      "show_runner",
      "close_executor",
      "close_runner",
      "stop_executor",
      "stop_runner",
    }) do
      old[name] = utils[name]
      utils[name] = function(opts)
        calls[name] = opts.name
      end
    end
    local ok, err = pcall(function()
      cmake.open_executor()
      cmake.open_runner()
      cmake.close_executor()
      cmake.close_runner()
      cmake.stop_executor()
      cmake.stop_runner()
      assert.equals(cmake.get_config().executor.name, calls.show_executor)
      assert.equals(cmake.get_config().runner.name, calls.show_runner)
      assert.equals(cmake.get_config().executor.name, calls.close_executor)
      assert.equals(cmake.get_config().runner.name, calls.close_runner)
      assert.equals(cmake.get_config().executor.name, calls.stop_executor)
      assert.equals(cmake.get_config().runner.name, calls.stop_runner)
    end)
    for name, fn in pairs(old) do
      utils[name] = fn
    end
    assert.is_true(ok, err)
  end)

  it("changes the source directory through the public command and regenerates", function()
    local called = false
    cmake.generate = function()
      called = true
    end
    cmake.select_cwd({ args = dir .. "/b" })
    assert.equals(vim.fs.normalize(dir .. "/b"), vim.fs.normalize(cmake.get_config().cwd))
    assert.is_true(called)
  end)

  it("does not regenerate on save when configured with regeneration disabled", function()
    local count = 0
    cmake.generate = function()
      count = count + 1
    end
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/a/CMakeLists.txt"))
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { "# edited" })
    vim.cmd("write")
    assert.equals(0, count)
  end)

  it("keeps previous base settings when the popup contains invalid Lua", function()
    local config = cmake.get_config()
    local original = vim.deepcopy(config.base_settings)
    cmake.settings()
    local window = require("cmake-tools.window")
    vim.api.nvim_buf_set_lines(window.bufh, 0, -1, false, { "not valid lua @" })
    vim.cmd("write")
    assert.same(original, config.base_settings)
    window.close_menu()
    assert.same(original, config.base_settings)
  end)

  it("resets omitted options on repeated setup and isolates config tables from const", function()
    local const = require("cmake-tools.const")
    cmake.setup({
      cmake_generate_options = { "-DCUSTOM=1" },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
    assert.same({ "-DCUSTOM=1" }, cmake.get_generate_options())
    table.insert(cmake.get_config().base_settings.generate_options, "-DMUTATED=1")
    assert.same({ "-DCUSTOM=1" }, const.cmake_generate_options)

    cmake.setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
    assert.same({ "-DCMAKE_EXPORT_COMPILE_COMMANDS=1" }, cmake.get_generate_options())
  end)

  it(
    "expands build directory using global cmake_kits_path in Config:update_build_directory",
    function()
      local global_kits = dir .. "/global-kits.json"
      vim.fn.writefile({ '[{"name":"custom-kit","generator":"Ninja"}]' }, global_kits)
      cmake.setup({
        cmake_use_preset = false,
        cmake_kits_path = global_kits,
        cmake_build_directory = "out/${kit}",
        cmake_regenerate_on_save = false,
        cmake_virtual_text_support = false,
      })
      local config = cmake.get_config()
      config.kit = "custom-kit"
      config:update_build_directory()
      assert.equals(
        vim.fs.normalize(dir .. "/a/out/custom-kit"),
        vim.fs.normalize(config:build_directory_path())
      )
    end
  )

  it("evaluates settings popup in an empty environment and executes once", function()
    _G.__cmake_tools_test_probe = 0
    cmake.settings()
    local window = require("cmake-tools.window")
    assert.is_true(window.is_open())
    local lines = {
      "_G.__cmake_tools_test_probe = (_G.__cmake_tools_test_probe or 0) + 1",
      "return { build_dir = 'out' }",
    }
    vim.api.nvim_buf_set_lines(window.bufh, 0, -1, false, lines)
    vim.cmd("write")
    local probe = _G.__cmake_tools_test_probe
    _G.__cmake_tools_test_probe = nil
    window.close_menu()
    assert.equals(0, probe)
  end)

  it("restores a nested source before checking for CMakeLists and saving on exit", function()
    local session = require("cmake-tools.session")
    local parent = vim.fs.dirname(vim.uv.cwd())
    local cfg = cmake.get_config()
    cfg.launch_target = "selected"
    session.save(parent, cfg)
    vim.cmd.cd(vim.fn.fnameescape(parent))
    vim.api.nvim_exec_autocmds("VimLeavePre", { group = "cmaketools" })
    assert.equals("selected", session.load(parent).launch_target)
    assert.equals(cfg.cwd, cmake.get_config().cwd)
    vim.cmd.cd("b")
    assert.equals("selected", session.load(parent).launch_target)
  end)

  it("ignores writes and close from a previous project's settings", function()
    local old = cmake.get_config()
    local before = old.base_settings.build_dir
    local calls = 0
    cmake.generate = function()
      calls = calls + 1
    end
    cmake.settings()
    local window = require("cmake-tools.window")
    vim.cmd.cd("../b")
    local build = cmake.get_config():build_directory_path()
    vim.api.nvim_buf_set_lines(window.bufh, 0, -1, false, { "return { build_dir = 'foreign' }" })
    vim.cmd.write()
    window.close_menu()
    assert.equals(before, old.base_settings.build_dir)
    assert.equals(build, cmake.get_config():build_directory_path())
    assert.equals(0, calls)
  end)

  it("clears the optional kits path on a fresh setup", function()
    cmake.setup({ cmake_kits_path = dir .. "/old.json" })
    cmake.setup({})
    assert.is_nil(cmake.get_config().cmake_kits_path)
  end)

  it("normalizes a legacy string build target on restore", function()
    local session = require("cmake-tools.session")
    local cfg = cmake.get_config()
    cfg.build_target = "app"
    session.save(cfg.cwd, cfg)
    assert.same({ "app" }, session.load(cfg.cwd).build_target)
  end)

  it("does not write an empty session on exit or cd from a non-CMake directory", function()
    local session = require("cmake-tools.session")
    local empty = dir .. "/empty"
    vim.fn.mkdir(empty, "p")
    vim.cmd.cd(vim.fn.fnameescape(empty))
    cmake.setup({
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
    local session_dir = vim.fn.stdpath("data") .. "/cmake_tools_nvim/"
    local before = vim.fn.glob(session_dir .. "*", false, true)
    vim.api.nvim_exec_autocmds("VimLeavePre", { group = "cmaketools" })
    assert.same(before, vim.fn.glob(session_dir .. "*", false, true))
    assert.same({}, session.load(empty))

    vim.cmd.cd(vim.fn.fnameescape(dir .. "/b"))
    assert.same(before, vim.fn.glob(session_dir .. "*", false, true))
    assert.same({}, session.load(empty))
  end)
end)
