describe("ctest_extra_args configuration and persistence", function()
  local root = vim.fn.getcwd()
  local dir
  local session_paths
  local cmake
  local const
  local Config
  local session

  local function session_file_for(cwd)
    local key = cwd
    if vim.fn.has("win32") == 1 then
      key = key:gsub("/", "\\"):lower()
    end
    local path = vim.fn.stdpath("data") .. "/cmake_tools_nvim/" .. vim.fn.sha256(key) .. ".json"
    table.insert(session_paths, path)
    return path
  end

  before_each(function()
    session_paths = {}
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))

    cmake = require("cmake-tools")
    const = require("cmake-tools.const")
    Config = require("cmake-tools.config")
    session = require("cmake-tools.session")

    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = "out",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
    })
  end)

  after_each(function()
    local window = require("cmake-tools.window")
    if window.is_open() then
      window.close_menu()
    end
    vim.cmd("enew!")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    for _, path in ipairs(session_paths) do
      vim.fn.delete(path)
      vim.fn.delete((path:gsub("%.json$", ".lua")))
    end
    vim.fn.delete(dir, "rf")
  end)

  it("defaults ctest_extra_args to an empty list and isolates it from const", function()
    assert.same({}, const.ctest_extra_args)

    local config1 = Config:new(const)
    local config2 = Config:new(const)
    assert.same({}, config1.base_settings.ctest_extra_args)
    assert.same({}, config1:ctest_extra_args())

    table.insert(config1.base_settings.ctest_extra_args, "--output-on-failure")
    assert.same({}, const.ctest_extra_args)
    assert.same({}, config2.base_settings.ctest_extra_args)
  end)

  it("deep-copies user ctest_extra_args into Config.base_settings", function()
    local local_const = vim.deepcopy(const)
    local_const.ctest_extra_args = { "-j", "6", "--output-on-failure" }

    local config = Config:new(local_const)
    assert.same({ "-j", "6", "--output-on-failure" }, config.base_settings.ctest_extra_args)
    assert.same({ "-j", "6", "--output-on-failure" }, config:ctest_extra_args())

    table.insert(config.base_settings.ctest_extra_args, "-V")
    assert.same({ "-j", "6", "--output-on-failure" }, local_const.ctest_extra_args)

    table.insert(local_const.ctest_extra_args, "--stop-on-failure")
    assert.same({ "-j", "6", "--output-on-failure", "-V" }, config.base_settings.ctest_extra_args)
  end)

  it("resets ctest_extra_args on repeated setup calls", function()
    cmake.setup({
      cmake_use_preset = false,
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      ctest_extra_args = { "--output-on-failure", "-j", "4" },
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
    })

    assert.same(
      { "--output-on-failure", "-j", "4" },
      cmake.get_config().base_settings.ctest_extra_args
    )
    table.insert(cmake.get_config().base_settings.ctest_extra_args, "-V")
    assert.same({ "--output-on-failure", "-j", "4" }, const.ctest_extra_args)

    cmake.setup({
      cmake_use_preset = false,
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
    })

    assert.same({}, const.ctest_extra_args)
    assert.same({}, cmake.get_config().base_settings.ctest_extra_args)
  end)

  it("persists ctest_extra_args in sessions and tolerates legacy or invalid sessions", function()
    local cwd = vim.fn.tempname()
    local path = session_file_for(cwd)

    -- Unchanged defaults are not saved as dirty base_settings
    const.setup({ ctest_extra_args = { "--output-on-failure" } })
    session.setup(const)
    local config = Config:new(const)
    session.save(cwd, config)
    assert.is_nil(session.load(cwd).base_settings)

    -- Modified ctest_extra_args round-trips cleanly
    config.base_settings.ctest_extra_args = { "--output-on-failure", "-j", "4" }
    session.save(cwd, config)
    local loaded = session.load(cwd)
    assert.same({ "--output-on-failure", "-j", "4" }, loaded.base_settings.ctest_extra_args)

    const.setup({})
    local restored = session.update(Config:new(const), loaded)
    assert.same({ "--output-on-failure", "-j", "4" }, restored.base_settings.ctest_extra_args)

    -- Explicit empty list override clears a non-empty setup default
    const.setup({ ctest_extra_args = { "--output-on-failure" } })
    session.setup(const)
    local cleared = Config:new(const)
    cleared.base_settings.ctest_extra_args = {}
    session.save(cwd, cleared)
    local cleared_loaded = session.load(cwd)
    assert.same({}, cleared_loaded.base_settings.ctest_extra_args)
    local cleared_restored = session.update(Config:new(const), cleared_loaded)
    assert.same({}, cleared_restored.base_settings.ctest_extra_args)

    -- Legacy v1 JSON session without ctest_extra_args keeps setup defaults
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile({
      vim.json.encode({
        version = 1,
        config = {
          base_settings = {
            build_options = { "-j2" },
          },
        },
      }),
    }, path)
    local legacy = session.load(cwd)
    assert.is_nil(legacy.base_settings.ctest_extra_args)
    const.setup({ ctest_extra_args = { "--stop-on-failure" } })
    local legacy_restored = session.update(Config:new(const), legacy)
    assert.same({ "-j2" }, legacy_restored.base_settings.build_options)
    assert.same({ "--stop-on-failure" }, legacy_restored.base_settings.ctest_extra_args)

    -- Invalid ctest_extra_args entries in a session are ignored
    vim.fn.writefile({
      vim.json.encode({
        version = 1,
        config = {
          base_settings = {
            ctest_extra_args = { 123, true },
          },
        },
      }),
    }, path)
    assert.is_nil(session.load(cwd).base_settings.ctest_extra_args)

    vim.fn.writefile({
      vim.json.encode({
        version = 1,
        config = {
          base_settings = {
            ctest_extra_args = "not-a-list",
          },
        },
      }),
    }, path)
    assert.is_nil(session.load(cwd).base_settings.ctest_extra_args)
  end)

  it("exposes, edits, and persists ctest_extra_args through CMakeSettings", function()
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = "out",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      ctest_extra_args = { "--output-on-failure" },
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
    })

    local config = cmake.get_config()
    session_file_for(config.cwd)

    cmake.settings()
    local window = require("cmake-tools.window")
    assert.is_true(window.is_open())

    local lines = vim.api.nvim_buf_get_lines(window.bufh, 0, -1, false)
    local joined = table.concat(lines, "\n")
    assert.is_truthy(joined:find("ctest_extra_args", 1, true))

    local settings = vim.deepcopy(config.base_settings)
    settings.ctest_extra_args = { "--output-on-failure", "--stop-on-failure" }
    local content = vim.split("return " .. vim.inspect(settings), "\n", { plain = true })
    vim.api.nvim_buf_set_lines(window.bufh, 0, -1, false, content)
    vim.cmd("write")
    window.close_menu()

    assert.same(
      { "--output-on-failure", "--stop-on-failure" },
      config.base_settings.ctest_extra_args
    )

    session.save(config.cwd, config)
    local loaded = session.load(config.cwd)
    assert.same(
      { "--output-on-failure", "--stop-on-failure" },
      loaded.base_settings.ctest_extra_args
    )
    local restored = session.update(Config:new(const), loaded)
    assert.same(
      { "--output-on-failure", "--stop-on-failure" },
      restored.base_settings.ctest_extra_args
    )
  end)
end)
