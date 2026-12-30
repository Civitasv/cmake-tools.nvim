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
end)
