describe("File API boundaries", function()
  local dir
  local config
  local Types = require("cmake-tools.types")

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    config = require("cmake-tools.config"):new(require("cmake-tools.const"))
    config:update_build_dir(dir)
    vim.fn.mkdir(config.reply_directory.filename, "p")
  end)

  after_each(function()
    vim.fn.delete(dir, "rf")
  end)

  local function reply(name, data)
    vim.fn.writefile({ vim.json.encode(data) }, config.reply_directory.filename .. "/" .. name)
  end

  it("reports missing replies and missing launch targets", function()
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_cmake_files().code)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_codemodel_targets().code)
    assert.equals(Types.NOT_SELECT_LAUNCH_TARGET, config:check_launch_target().code)
    reply("codemodel-v2-fixture.json", { configurations = { { name = "Debug", targets = {} } } })
    config.launch_target = "missing"
    assert.equals(Types.NOT_A_LAUNCH_TARGET, config:check_launch_target().code)
  end)

  it("does not allow a library to be selected as an executable", function()
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "lib", jsonFile = "target-lib.json" } } },
      },
    })
    reply("target-lib.json", { name = "lib", type = "STATIC_LIBRARY" })
    config.launch_target = "lib"
    assert.equals(Types.NOT_EXECUTABLE, config:check_launch_target().code)
  end)

  it("returns a failed result for a missing target reply", function()
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "app", jsonFile = "target-app.json" } } },
      },
    })
    config.launch_target = "app"
    config.build_target = { "app" }
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:check_launch_target().code)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:check_build_target().code)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:build_targets().code)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:launch_targets().code)
  end)

  it("returns a failed result for a malformed target reply", function()
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "app", jsonFile = "target-app.json" } } },
      },
    })
    reply("target-app.json", { name = "app", type = 1 })
    config.launch_target = "app"
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:check_launch_target().code)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:build_targets().code)
  end)

  it("rejects a malformed latest index instead of falling back to stale replies", function()
    reply("codemodel-v2-fixture.json", { configurations = { { name = "Debug", targets = {} } } })
    reply("index-2026-01-01T00-00-00-0000.json", { reply = 1 })
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_codemodel_targets().code)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_cmake_files().code)
  end)

  it("lists utility targets with no sources without throwing", function()
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "custom", jsonFile = "target-custom.json" } } },
      },
    })
    reply("target-custom.json", {
      name = "custom",
      type = "UTILITY",
      paths = { build = "." },
    })
    local result = config:build_targets_with_sources()
    assert.is_true(result:is_ok())
    assert.same({ "custom" }, result.data.targets)
    assert.same({}, result.data.sources)
  end)

  it("preserves absolute executable and source paths in the target model", function()
    local artifact = dir .. "/external/app"
    local source = dir .. "/external/main.c"
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "app", jsonFile = "target-app.json" } } },
      },
    })
    reply("target-app.json", {
      name = "app",
      type = "EXECUTABLE",
      paths = { build = "." },
      artifacts = { { path = artifact } },
      sources = { { path = source } },
    })
    local result = config:launch_targets_with_sources()
    assert.is_true(result:is_ok())
    assert.equals(vim.fs.normalize(artifact), vim.fs.normalize(result.data.abs_paths[1]))
    assert.equals(vim.fs.normalize(source), vim.fs.normalize(result.data.sources[1].path))
  end)

  it("refreshes source mappings when the build directory changes", function()
    local function fixture(name)
      vim.fn.mkdir(config.reply_directory.filename, "p")
      reply("codemodel-v2-fixture.json", {
        configurations = {
          { name = "Debug", targets = { { name = name, jsonFile = "target-fixture.json" } } },
        },
      })
      reply("target-fixture.json", {
        name = name,
        type = "UTILITY",
        paths = { build = "." },
      })
    end
    fixture("old")
    assert.same({ "old" }, config:build_targets_with_sources().data.targets)
    config:update_build_dir(dir .. "/other")
    fixture("new")
    assert.same({ "new" }, config:build_targets_with_sources().data.targets)
  end)

  it("refreshes source mappings when the selected configuration changes", function()
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "debug", jsonFile = "target-debug.json" } } },
        { name = "Release", targets = { { name = "release", jsonFile = "target-release.json" } } },
      },
    })
    for _, name in ipairs({ "debug", "release" }) do
      reply("target-" .. name .. ".json", {
        name = name,
        type = "UTILITY",
        paths = { build = "." },
      })
    end
    config.build_type = "Debug"
    assert.same({ "debug" }, config:build_targets_with_sources().data.targets)
    config.build_type = "Release"
    assert.same({ "release" }, config:build_targets_with_sources().data.targets)
  end)

  it("returns no picker files when a target reply disappears", function()
    local old = package.loaded["cmake-tools"]
    package.loaded["cmake-tools"] = {
      get_config = function()
        return config
      end,
    }
    local ok, files = pcall(function()
      return require("cmake-tools.file_picker").get_files_from_target({
        name = "app",
        jsonFile = "target-app.json",
      })
    end)
    package.loaded["cmake-tools"] = old
    assert.is_true(ok, tostring(files))
    assert.same({}, files)
  end)

  it("refreshes source mappings after external CMake publishes a new index", function()
    local function publish(name, stamp)
      reply("target-" .. name .. ".json", {
        name = name,
        type = "UTILITY",
        paths = { build = "." },
      })
      reply("codemodel-v2-" .. name .. ".json", {
        configurations = {
          {
            name = "Debug",
            targets = { { name = name, jsonFile = "target-" .. name .. ".json" } },
          },
        },
      })
      reply("index-" .. stamp .. ".json", {
        reply = { ["codemodel-v2"] = { jsonFile = "codemodel-v2-" .. name .. ".json" } },
      })
    end
    publish("old", "2026-01-01T00-00-00-0000")
    assert.same({ "old" }, config:build_targets_with_sources().data.targets)
    local directory = config.reply_directory.filename
    local stat = assert(vim.loop.fs_stat(directory))
    publish("new", "2026-01-01T00-00-01-0000")
    assert(vim.loop.fs_utime(directory, stat.atime.sec, stat.mtime.sec + 2))
    assert.same({ "new" }, config:build_targets_with_sources().data.targets)
  end)

  it("keeps a failed source lookup cached until a fresh reply is published", function()
    local first = config:build_targets_with_sources()
    assert.is_false(first:is_ok())
    assert.equals(first, config:build_targets_with_sources())
    reply("codemodel-v2-new.json", { configurations = { { name = "Debug", targets = {} } } })
    local now = vim.uv.fs_stat(config.reply_directory.filename).mtime.sec + 1
    vim.uv.fs_utime(config.reply_directory.filename, now, now)
    assert.is_true(config:build_targets_with_sources():is_ok())
  end)

  it("returns an empty target map and separate error for missing replies", function()
    local targets, err = config:get_code_model_info()
    assert.same({}, targets)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, err.code)
  end)

  it("matches source case exactly on POSIX and folds it on Windows", function()
    reply("codemodel-v2-base.json", {
      configurations = {
        { name = "Debug", targets = { { name = "app", jsonFile = "target.json" } } },
      },
    })
    reply(
      "target.json",
      { name = "app", type = "UTILITY", paths = { build = "." }, sources = { { path = "Foo.c" } } }
    )
    assert.equals(1, #config:targets_for_source(config.cwd .. "/Foo.c"))
    assert.equals(vim.fn.has("win32"), #config:targets_for_source(config.cwd .. "/foo.c"))
  end)

  it("reports invalid target references and artifacts without indexing scalars", function()
    config.launch_target = "app"
    config.build_target = { "app" }
    reply("codemodel-v2-base.json", { configurations = { { targets = { 1 } } } })
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_launch_target().code)
    reply(
      "codemodel-v2-base.json",
      { configurations = { { targets = { { name = "app", jsonFile = "target.json" } } } } }
    )
    reply("target.json", { name = "app", type = "EXECUTABLE", artifacts = { 1 } })
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_build_target().code)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_launch_target().code)
  end)

  it("matches multi-dimensional variant buildType and refreshes source cache", function()
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "debug", jsonFile = "target-debug.json" } } },
        { name = "Release", targets = { { name = "release", jsonFile = "target-release.json" } } },
      },
    })
    for _, name in ipairs({ "debug", "release" }) do
      reply("target-" .. name .. ".json", {
        name = name,
        type = "EXECUTABLE",
        paths = { build = "." },
        artifacts = { { path = name .. "/app" } },
      })
    end

    config.build_type = "Release + Static"
    config.variant = { buildType = "Release", linkage = "Static" }
    local targets = config:get_codemodel_targets()
    assert.is_true(targets:is_ok())
    assert.equals("release", targets.data[1].name)

    local info, err = config:get_code_model_info()
    assert.is_nil(err)
    assert.is_not_nil(info.release)
    assert.is_nil(info.debug)

    assert.same({ "release" }, config:build_targets_with_sources().data.targets)

    config.variant = { buildType = "Debug", linkage = "Static" }
    assert.same({ "debug" }, config:build_targets_with_sources().data.targets)
  end)

  it("matches codemodel configurations case-insensitively and handles empty lists", function()
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "debug", jsonFile = "target-debug.json" } } },
        { name = "Release", targets = { { name = "release", jsonFile = "target-release.json" } } },
      },
    })
    config.build_type = "release"
    local result = config:get_codemodel_targets()
    assert.is_true(result:is_ok())
    assert.equals("release", result.data[1].name)

    config.build_type = "Release + Static"
    config.variant = { buildType = "release", linkage = "static" }
    result = config:get_codemodel_targets()
    assert.is_true(result:is_ok())
    assert.equals("release", result.data[1].name)

    config.variant = nil
    config.build_type = "Unknown"
    result = config:get_codemodel_targets()
    assert.is_true(result:is_ok())
    assert.equals("debug", result.data[1].name)

    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "release", targets = { { name = "lower", jsonFile = "target-lower.json" } } },
        { name = "Release", targets = { { name = "exact", jsonFile = "target-exact.json" } } },
      },
    })
    config.build_type = "Release"
    result = config:get_codemodel_targets()
    assert.is_true(result:is_ok())
    assert.equals("exact", result.data[1].name)

    reply("codemodel-v2-fixture.json", { configurations = {} })
    result = config:get_codemodel_targets()
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, result.code)
  end)

  it("reads generator metadata from the latest File API index", function()
    local FileAPI = require("cmake-tools.file_api")
    local generators = {
      { name = "Visual Studio 17 2022", multiConfig = true, platform = "x64" },
      { name = "Xcode", multiConfig = true },
      { name = "Ninja Multi-Config", multiConfig = true },
      { name = "Ninja", multiConfig = false },
      { name = "Unix Makefiles", multiConfig = false },
      { name = "Green Hills MULTI", multiConfig = false },
    }
    for idx, expected in ipairs(generators) do
      local stamp = string.format("2026-01-01T00-00-%02d-0000", idx)
      reply("index-" .. stamp .. ".json", {
        cmake = { generator = expected },
        reply = {},
      })
      local actual = FileAPI.get_generator(config.reply_directory)
      assert.is_not_nil(actual)
      assert.equals(expected.name, actual.name)
      assert.equals(expected.multiConfig, actual.multiConfig)
      assert.equals(expected.platform, actual.platform)
    end
  end)

  it("returns nil for missing or malformed generator metadata without stale fallback", function()
    local FileAPI = require("cmake-tools.file_api")
    assert.is_nil(FileAPI.get_generator(dir .. "/missing-reply"))
    assert.is_nil(FileAPI.get_generator(config.reply_directory))

    reply("index-2026-01-01T00-00-00-0000.json", {
      cmake = { generator = { name = "Visual Studio 17 2022", multiConfig = true } },
      reply = {},
    })
    reply("index-2026-01-01T00-00-01-0000.json", { reply = {} })
    assert.is_nil(FileAPI.get_generator(config.reply_directory))

    reply("index-2026-01-01T00-00-02-0000.json", {
      cmake = { generator = { name = "", multiConfig = true } },
      reply = {},
    })
    assert.is_nil(FileAPI.get_generator(config.reply_directory))

    vim.fn.writefile(
      { "{not valid json" },
      config.reply_directory.filename .. "/index-2026-01-01T00-00-03-0000.json"
    )
    assert.is_nil(FileAPI.get_generator(config.reply_directory))
  end)

  it(
    "resolves generator names via File API with CMakeCache fallback and maps default target",
    function()
      assert.is_nil(config:get_generator_name())
      assert.equals("all", config:default_build_target())

      -- CMakeCache.txt fallback handles CRLF and ignores CMAKE_GENERATOR_PLATFORM.
      vim.fn.writefile({
        "CMAKE_GENERATOR_PLATFORM:INTERNAL=x64\r",
        "CMAKE_GENERATOR:INTERNAL=Visual Studio 17 2022\r",
      }, dir .. "/CMakeCache.txt", "b")
      assert.equals("Visual Studio 17 2022", config:get_generator_name())
      assert.equals("ALL_BUILD", config:default_build_target())

      -- File API index takes precedence over CMakeCache.txt.
      local cases = {
        { name = "Visual Studio", multiConfig = true, expected = "ALL_BUILD" },
        { name = "Visual Studio 17 2022", multiConfig = true, expected = "ALL_BUILD" },
        { name = "Xcode", multiConfig = true, expected = "ALL_BUILD" },
        { name = "Green Hills MULTI", multiConfig = false, expected = "ALL_BUILD" },
        { name = "Ninja", multiConfig = false, expected = "all" },
        { name = "Ninja Multi-Config", multiConfig = true, expected = "all" },
        { name = "Unix Makefiles", multiConfig = false, expected = "all" },
        { name = "MinGW Makefiles", multiConfig = false, expected = "all" },
        { name = "NMake Makefiles", multiConfig = false, expected = "all" },
      }
      for idx, case in ipairs(cases) do
        local stamp = string.format("2026-01-02T00-00-%02d-0000", idx)
        reply("index-" .. stamp .. ".json", {
          cmake = { generator = { name = case.name, multiConfig = case.multiConfig } },
          reply = {},
        })
        assert.equals(case.name, config:get_generator_name())
        assert.equals(case.expected, config:default_build_target())
      end
    end
  )
end)
