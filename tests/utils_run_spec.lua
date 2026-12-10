local stub_notification
local stub_runner

local function clear_modules()
  package.loaded["cmake-tools.utils"] = nil
  package.loaded["cmake-tools.notification"] = nil
  package.loaded["cmake-tools.runners"] = nil
  package.loaded["cmake-tools.executors"] = nil
end

describe("utils.run", function()
  before_each(function()
    clear_modules()

    stub_notification = {
      enabled = true,
      stop_calls = 0,
      start_calls = 0,
      notify_calls = {},
      notify = function(self, msg, level, opts)
        table.insert(self.notify_calls, { msg = msg, level = level, opts = opts })
      end,
      startSpinner = function(self)
        self.start_calls = self.start_calls + 1
      end,
      stopSpinner = function(self)
        self.stop_calls = self.stop_calls + 1
      end,
    }

    package.loaded["cmake-tools.notification"] = {
      new = function(_)
        return stub_notification
      end,
    }

    stub_runner = {
      run = function(_, _, _, _, _, _, on_exit, on_output)
        on_output("[ 50%] Running test", nil)
        on_exit(0)
      end,
    }

    package.loaded["cmake-tools.runners"] = {
      fake = stub_runner,
    }

    package.loaded["cmake-tools.executors"] = {
      fake = {},
    }
  end)

  after_each(function()
    clear_modules()
  end)

  it("stops spinner when run completes", function()
    local utils = require("cmake-tools.utils")

    utils.run("ctest", "", {}, {}, vim.loop.cwd(), { name = "fake", opts = {} }, nil)

    assert.equals(1, stub_notification.start_calls)
    assert.equals(1, stub_notification.stop_calls)
  end)

  it("completes once even when the backend emits a duplicate exit and late output", function()
    stub_runner.run = function(_, _, _, _, _, _, on_exit, on_output)
      on_exit(0)
      on_exit(1)
      on_output("[ 90%] Late output", nil)
    end
    local calls = {}
    require("cmake-tools.utils").run(
      "ctest",
      "",
      {},
      {},
      vim.loop.cwd(),
      { name = "fake", opts = {} },
      function(result)
        table.insert(calls, result)
      end
    )
    assert.equals(1, #calls)
    assert.is_true(calls[1]:is_ok())
    assert.equals(1, stub_notification.stop_calls)
    assert.equals(0, stub_notification.start_calls)
  end)

  it("reports a missing backend exit code as failure", function()
    stub_runner.run = function(_, _, _, _, _, _, on_exit)
      on_exit(nil)
    end
    local completed
    require("cmake-tools.utils").run(
      "ctest",
      "",
      {},
      {},
      vim.loop.cwd(),
      { name = "fake", opts = {} },
      function(result)
        completed = result
      end
    )
    assert.is_not_nil(completed)
    assert.is_false(completed:is_ok())
    assert.equals(1, stub_notification.stop_calls)
  end)

  it("reports a backend startup exception as one failed completion", function()
    stub_runner.run = function()
      error("cannot start fixture")
    end
    local calls = {}
    require("cmake-tools.utils").run(
      "ctest",
      "",
      {},
      {},
      vim.loop.cwd(),
      { name = "fake", opts = {} },
      function(result)
        table.insert(calls, result)
      end
    )
    assert.equals(1, #calls)
    assert.is_false(calls[1]:is_ok())
    assert.truthy(calls[1].message:find("cannot start fixture", 1, true))
    assert.equals(1, stub_notification.stop_calls)
  end)
end)
