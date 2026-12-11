describe("process adapter behavior", function()
  it("forwards Overseer task arguments, output and completion", function()
    local old_overseer = package.loaded.overseer
    local old_adapter = package.loaded["cmake-tools.overseer"]
    local events = {}
    local options
    local started = false
    local stopped = false
    local task = {
      exit_code = 7,
      subscribe = function(_, name, callback)
        events[name] = callback
      end,
      start = function()
        started = true
      end,
      is_running = function()
        return started and not stopped
      end,
      stop = function()
        stopped = true
      end,
    }
    package.loaded.overseer = {
      new_task = function(opts)
        options = opts
        return task
      end,
    }
    package.loaded["cmake-tools.overseer"] = nil
    local ok, err = pcall(function()
      local adapter = require("cmake-tools.overseer")
      local code
      local output = {}
      adapter.run("cmake", "", { MODE = "dev" }, { "--build", "a path" }, vim.loop.cwd(), {
        new_task_opts = { name = "fixture" },
      }, function(value)
        code = value
      end, function(line)
        table.insert(output, line)
      end)
      assert.is_true(started)
      assert.equals("cmake", options.cmd)
      assert.same({ "--build", "a path" }, options.args)
      assert.same({ MODE = "dev" }, options.env)
      events.on_output_lines(task, { "one", "two" })
      events.on_complete(task, "FAILURE")
      assert.is_true(vim.wait(5000, function()
        return code ~= nil and #output == 2
      end, 20))
      assert.same({ "one", "two" }, output)
      assert.equals(7, code)
      adapter.stop({})
      assert.is_true(stopped)
    end)
    package.loaded.overseer = old_overseer
    package.loaded["cmake-tools.overseer"] = old_adapter
    assert.is_true(ok, err)
  end)

  it("quotes paths and arguments in Vimux command preparation", function()
    local vimux = require("cmake-tools.vimux")
    local command = vimux.prepare_cmd_for_run("cmake", {}, { "--build", "a path" }, "/tmp/a path")
    assert.is_truthy(command:find('"/tmp/a path"', 1, true))
    assert.is_truthy(command:find('"a path"', 1, true))
    assert.is_truthy(command:find("cmake --build", 1, true))
  end)

  it("starts with no native terminal job and tracks differing buffers", function()
    local terminal = require("cmake-tools.terminal")
    assert.is_false(terminal.has_active_job({}))
    local difference = terminal.symmetric_difference({ 1, 2 }, { 2, 3 })
    table.sort(difference)
    assert.same({ 1, 3 }, difference)
  end)

  it("reports Overseer task creation failure through the completion callback", function()
    local old_overseer = package.loaded.overseer
    local old_adapter = package.loaded["cmake-tools.overseer"]
    package.loaded.overseer = {
      new_task = function()
        error("fixture task creation failure")
      end,
    }
    package.loaded["cmake-tools.overseer"] = nil
    local ok, err = pcall(function()
      local adapter = require("cmake-tools.overseer")
      local calls = 0
      local code
      adapter.run("cmake", "", {}, {}, vim.loop.cwd(), { new_task_opts = {} }, function(value)
        calls = calls + 1
        code = value
      end)
      assert.equals(1, calls)
      assert.is_not_nil(code)
      assert.is_not_equal(0, code)
      assert.is_false(adapter.has_active_job({}))
    end)
    package.loaded.overseer = old_overseer
    package.loaded["cmake-tools.overseer"] = old_adapter
    assert.is_true(ok, err)
  end)

  it("does not load optional plugins when only their adapters are imported", function()
    local plugins = { "overseer", "toggleterm", "toggleterm.terminal" }
    local loaded, preload, adapters = {}, {}, {}
    local imports = 0
    for _, name in ipairs(plugins) do
      loaded[name] = package.loaded[name]
      preload[name] = package.preload[name]
      package.loaded[name] = nil
      package.preload[name] = function()
        imports = imports + 1
        return {}
      end
    end
    for _, name in ipairs({ "cmake-tools.overseer", "cmake-tools.toggleterm" }) do
      adapters[name] = package.loaded[name]
      package.loaded[name] = nil
    end
    local ok, err = pcall(function()
      local overseer = require("cmake-tools.overseer")
      local toggleterm = require("cmake-tools.toggleterm")
      assert.equals(0, imports)
      assert.is_true(overseer.is_installed())
      assert.is_true(toggleterm.is_installed())
      assert.is_true(imports > 0)
    end)
    for _, name in ipairs(plugins) do
      package.loaded[name] = loaded[name]
      package.preload[name] = preload[name]
    end
    for _, name in ipairs({ "cmake-tools.overseer", "cmake-tools.toggleterm" }) do
      package.loaded[name] = adapters[name]
    end
    assert.is_true(ok, err)
  end)
end)
