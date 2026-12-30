describe("preset condition and inheritance contracts", function()
  local Preset = require("cmake-tools.preset")

  local function enabled(condition)
    local preset = Preset:new(vim.fn.getcwd(), {
      name = "fixture",
      environment = { MODE = "dev" },
      condition = condition,
    }, function() end)
    return not preset.disabled
  end

  it("evaluates equality, inequality and environment macros", function()
    assert.is_true(enabled({ type = "equals", lhs = "$env{MODE}", rhs = "dev" }))
    assert.is_false(enabled({ type = "equals", lhs = "a", rhs = "b" }))
    assert.is_true(enabled({ type = "notEquals", lhs = "a", rhs = "b" }))
    assert.is_false(enabled({ type = "notEquals", lhs = "a", rhs = "a" }))
  end)

  it("evaluates membership, negation and nested conjunctions", function()
    local yes = { type = "inList", string = "dev", list = { "dev", "release" } }
    local no = { type = "notInList", string = "dev", list = { "dev" } }
    assert.is_true(enabled(yes))
    assert.is_false(enabled(no))
    assert.is_true(enabled({ type = "not", condition = no }))
    assert.is_false(enabled({ type = "allOf", conditions = { yes, no } }))
    assert.is_true(enabled({ type = "allOf", conditions = { yes, yes } }))
    assert.is_true(enabled({ type = "anyOf", conditions = { no, yes } }))
  end)

  it("rejects circular environment references", function()
    local ok, err = pcall(function()
      Preset:new(vim.fn.getcwd(), {
        name = "cycle",
        environment = { A = "$env{B}", B = "$env{A}" },
      }, function() end)
    end)
    assert.is_false(ok)
    assert.is_truthy(tostring(err):find("Circular reference", 1, true))
  end)

  it("keeps child overrides and fills missing values from multiple parents", function()
    local parents = {
      first = { name = "first", environment = { MODE = "first", KEEP = "one" } },
      second = { name = "second", environment = { MODE = "second", OTHER = "two" } },
    }
    local child = Preset:new(vim.fn.getcwd(), {
      name = "child",
      inherits = { "first", "second" },
      environment = { MODE = "child" },
      cacheVariables = { VALUE = { type = "STRING", value = "$env{MODE}" } },
    }, function(name)
      return parents[name]
    end)
    assert.same({ MODE = "child", KEEP = "one", OTHER = "two" }, child.environment)
    assert.equals("child", child.cacheVariables.VALUE)
  end)

  it("inherits generator from parent presets and expands generator macros", function()
    local parents = {
      grandparent = { name = "grandparent", generator = "Ninja Multi-Config" },
      first = { name = "first", inherits = "grandparent" },
      second = { name = "second", generator = "Xcode" },
    }
    local inherited = Preset:new(vim.fn.getcwd(), {
      name = "child",
      inherits = { "first", "second" },
      binaryDir = "${sourceDir}/build/${generator}",
    }, function(name)
      return parents[name]
    end)
    assert.equals("Ninja Multi-Config", inherited.generator)
    assert.is_true(inherited:is_multi_config())
    assert.equals("./build/Ninja Multi-Config", inherited.binaryDirExpanded)

    local overridden = Preset:new(vim.fn.getcwd(), {
      name = "override",
      inherits = "grandparent",
      generator = "Ninja",
    }, function(name)
      return parents[name]
    end)
    assert.equals("Ninja", overridden.generator)
    assert.is_false(overridden:is_multi_config())
  end)

  it("inherits BuildPreset fields across single and multi-inheritance chains", function()
    local BuildPreset = require("cmake-tools.build_preset")
    local raw = {
      grandparent = {
        name = "grandparent",
        hidden = true,
        displayName = "Hidden Grandparent",
        description = "Should not leak",
        configurePreset = "gp-cfg",
        configuration = "RelWithDebInfo",
        targets = { "gp-target" },
        jobs = 8,
        cleanFirst = true,
        verbose = true,
        inheritConfigureEnvironment = true,
        resolvePackageReferences = "on",
        nativeToolOptions = { "-k", "0" },
        environment = { GP = "1", SHARED = "gp", OVERRIDE = "gp" },
      },
      first = {
        name = "first",
        hidden = true,
        inherits = "grandparent",
        targets = "first-target",
        environment = { FIRST = "1", SHARED = "first" },
      },
      second = {
        name = "second",
        hidden = true,
        configurePreset = "second-cfg",
        configuration = "Release",
        targets = { "second-target" },
        jobs = 2,
        nativeToolOptions = { "-j2" },
        environment = { SECOND = "2", SHARED = "second" },
      },
    }
    local function get_preset(name)
      return raw[name]
    end

    local inherited = BuildPreset:new(vim.fn.getcwd(), {
      name = "child",
      inherits = { "first", "second" },
      cleanFirst = false,
      environment = { OVERRIDE = "child" },
    }, get_preset)

    assert.is_nil(inherited.hidden)
    assert.is_nil(inherited.displayName)
    assert.is_nil(inherited.description)
    assert.equals("gp-cfg", inherited.configurePreset)
    assert.equals("RelWithDebInfo", inherited:get_build_type())
    assert.same({ "first-target" }, inherited:get_build_target())
    assert.equals(8, inherited.jobs)
    assert.is_false(inherited.cleanFirst)
    assert.is_true(inherited.verbose)
    assert.is_true(inherited.inheritConfigureEnvironment)
    assert.equals("on", inherited.resolvePackageReferences)
    assert.same({ "-k", "0" }, inherited.nativeToolOptions)
    assert.same({
      GP = "1",
      FIRST = "1",
      SECOND = "2",
      SHARED = "first",
      OVERRIDE = "child",
    }, inherited.environment)

    local child_override = BuildPreset:new(vim.fn.getcwd(), {
      name = "child-override",
      inherits = "first",
      configurePreset = "child-cfg",
      configuration = "Debug",
      targets = { "child-a", "child-b" },
      jobs = 4,
      nativeToolOptions = { "-v" },
    }, get_preset)

    assert.equals("child-cfg", child_override.configurePreset)
    assert.equals("Debug", child_override:get_build_type())
    assert.same({ "child-a", "child-b" }, child_override:get_build_target())
    assert.equals(4, child_override.jobs)
    assert.same({ "-v" }, child_override.nativeToolOptions)
  end)

  it("prevents infinite loops on circular BuildPreset and TestPreset inheritance", function()
    local BuildPreset = require("cmake-tools.build_preset")
    local TestPreset = require("cmake-tools.test_preset")
    local raw = {}
    raw.self_loop = { name = "self_loop", inherits = "self_loop", targets = "self-target" }
    raw.a = { name = "a", inherits = "b", configuration = "Debug", jobs = 4 }
    raw.b = { name = "b", inherits = "c", targets = { "from-b" } }
    raw.c = { name = "c", inherits = "a", configurePreset = "dev", configuration = "Release" }

    local function get_preset(name)
      return raw[name]
    end

    local self_preset = BuildPreset:new(vim.fn.getcwd(), raw.self_loop, get_preset)
    assert.same({ "self-target" }, self_preset:get_build_target())

    local cyclic = BuildPreset:new(vim.fn.getcwd(), raw.a, get_preset)
    assert.equals("dev", cyclic.configurePreset)
    assert.equals("Debug", cyclic:get_build_type())
    assert.same({ "from-b" }, cyclic:get_build_target())
    assert.equals(4, cyclic.jobs)

    local test_raw = {}
    test_raw.ta = { name = "ta", inherits = "tb", configuration = "Debug" }
    test_raw.tb = { name = "tb", inherits = "ta", configurePreset = "dev" }
    local cyclic_test = TestPreset.new(vim.fn.getcwd(), test_raw.ta, function(name)
      return test_raw[name]
    end)
    assert.equals("dev", cyclic_test.configurePreset)
    assert.equals("Debug", cyclic_test.configuration)
  end)

  it("resolves inherited BuildPreset and TestPreset fields through Presets:parse", function()
    local Presets = require("cmake-tools.presets")
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local ok, err = pcall(function()
      vim.fn.writefile({
        vim.json.encode({
          version = 4,
          configurePresets = {
            { name = "dev", generator = "Ninja", binaryDir = "${sourceDir}/out/dev" },
            {
              name = "off",
              generator = "Ninja",
              binaryDir = "${sourceDir}/out/off",
              condition = { type = "const", value = false },
            },
          },
          buildPresets = {
            -- Child listed before hidden parent to verify order independence.
            { name = "build-child", inherits = "build-base" },
            { name = "build-off-child", inherits = "build-off-base" },
            {
              name = "build-base",
              hidden = true,
              configurePreset = "dev",
              configuration = "Release",
              targets = { "app", "extra" },
              jobs = 6,
              nativeToolOptions = { "-v" },
              environment = { BUILD_FLAG = "on" },
            },
            {
              name = "build-off-base",
              hidden = true,
              configurePreset = "off",
            },
          },
          testPresets = {
            {
              name = "test-child",
              inherits = "test-base",
              output = { outputOnFailure = false },
              environment = { TEST_ENV = "child" },
            },
            {
              name = "test-base",
              hidden = true,
              configurePreset = "dev",
              configuration = "Release",
              output = { outputOnFailure = true, verbosity = "verbose" },
              execution = { jobs = 4 },
              environment = { TEST_ENV = "base", BASE_ONLY = "yes" },
            },
          },
        }),
      }, dir .. "/CMakePresets.json")

      local parsed = Presets:parse(dir)
      local bp = parsed:get_build_preset("build-child")
      assert.is_not_nil(bp)
      assert.equals("dev", bp.configurePreset)
      assert.equals("Release", bp:get_build_type())
      assert.same({ "app", "extra" }, bp:get_build_target())
      assert.equals(6, bp.jobs)
      assert.same({ "-v" }, bp.nativeToolOptions)
      assert.same({ BUILD_FLAG = "on" }, bp.environment)
      assert.is_nil(bp.hidden)

      local visible_builds = parsed:get_build_preset_names({ include_disabled = false })
      assert.is_true(vim.tbl_contains(visible_builds, "build-child"))
      assert.is_false(vim.tbl_contains(visible_builds, "build-off-child"))

      local tp = parsed:get_test_preset("test-child")
      assert.is_not_nil(tp)
      assert.equals("dev", tp.configurePreset)
      assert.equals("Release", tp.configuration)
      assert.same({ outputOnFailure = false, verbosity = "verbose" }, tp.output)
      assert.same({ jobs = 4 }, tp.execution)
      assert.same({ TEST_ENV = "child", BASE_ONLY = "yes" }, tp.environment)
    end)
    vim.fn.delete(dir, "rf")
    if not ok then
      error(err)
    end
  end)
end)
