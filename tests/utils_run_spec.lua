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

  it("only starts progress spinner on CMake percentage lines", function()
    stub_runner.run = function(_, _, _, _, _, _, on_exit, on_output)
      on_output("Scanning dependencies of target app", nil)
      on_output("[ 50%] Building C object main.c.o", nil)
      on_exit(0)
    end
    local utils = require("cmake-tools.utils")

    utils.run("ctest", "", {}, {}, vim.loop.cwd(), { name = "fake", opts = {} }, nil)

    assert.equals(1, stub_notification.start_calls)
    -- Initial command notification + 1 progress line + final exit notification = 3
    assert.equals(3, #stub_notification.notify_calls)
    assert.equals("[ 50%] Building C object main.c.o", stub_notification.notify_calls[2].msg)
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

  it("rejects an overlapping dispatch to the same backend without losing its owner", function()
    local exit
    local starts = 0
    local stops = 0
    stub_runner.run = function(_, _, _, _, _, _, on_exit)
      starts = starts + 1
      exit = on_exit
    end
    stub_runner.stop = function()
      stops = stops + 1
      exit(1)
    end
    package.loaded["cmake-tools.executors"].fake = stub_runner
    local utils = require("cmake-tools.utils")
    local opts = { name = "fake", opts = {} }
    local first
    local second
    utils.run("ctest", "", {}, {}, vim.loop.cwd(), opts, function(result)
      first = result
    end)
    utils.execute("cmake", "", {}, {}, vim.loop.cwd(), opts, function(result)
      second = result
    end)
    assert.equals(1, starts)
    assert.is_not_nil(second)
    assert.equals(require("cmake-tools.types").ANOTHER_JOB_RUNNING, second.code)
    utils.stop_executor(opts)
    assert.equals(0, stops)
    assert.is_nil(first)
    utils.stop_runner(opts)
    assert.equals(1, stops)
    assert.is_false(first:is_ok())
  end)

  it("does not let the executor stop a runner on a shared backend", function()
    local exit
    local stops = 0
    stub_runner.run = function(_, _, _, _, _, _, on_exit)
      exit = on_exit
    end
    stub_runner.stop = function()
      stops = stops + 1
      exit(1)
    end
    package.loaded["cmake-tools.executors"].fake = stub_runner
    local utils = require("cmake-tools.utils")
    local opts = { name = "fake", opts = {} }
    local completed
    utils.run("ctest", "", {}, {}, vim.loop.cwd(), opts, function(result)
      completed = result
    end)
    utils.stop_executor(opts)
    assert.equals(0, stops)
    assert.is_nil(completed)
    utils.stop_runner(opts)
    assert.equals(1, stops)
    assert.is_false(completed:is_ok())
  end)
end)

describe("notification lazy discovery and timer lifecycle", function()
  local saved_notify
  local saved_notification
  local saved_runners
  local saved_executors
  local saved_utils

  before_each(function()
    saved_notify = package.loaded.notify
    saved_notification = package.loaded["cmake-tools.notification"]
    saved_runners = package.loaded["cmake-tools.runners"]
    saved_executors = package.loaded["cmake-tools.executors"]
    saved_utils = package.loaded["cmake-tools.utils"]
    package.loaded.notify = nil
    package.loaded["cmake-tools.notification"] = nil
    package.loaded["cmake-tools.runners"] = nil
    package.loaded["cmake-tools.executors"] = nil
    package.loaded["cmake-tools.utils"] = nil
  end)

  after_each(function()
    package.loaded.notify = saved_notify
    package.loaded["cmake-tools.notification"] = saved_notification
    package.loaded["cmake-tools.runners"] = saved_runners
    package.loaded["cmake-tools.executors"] = saved_executors
    package.loaded["cmake-tools.utils"] = saved_utils
  end)

  it("discovers notify loaded after module require and closes spinner timer on exit", function()
    local Notification = require("cmake-tools.notification")
    Notification.setup({
      runner = { enabled = true },
      executor = { enabled = true },
      spinner = { ".", "o" },
      refresh_rate_ms = 50,
    })

    local messages = {}
    package.loaded.notify = function(msg)
      table.insert(messages, msg)
      return #messages
    end

    local created_timers = {}
    local ntfy = Notification:new("runner")
    assert.is_true(ntfy.enabled)
    table.insert(created_timers, ntfy.spinnerTimer)
    ntfy:close()
    assert.is_true(ntfy.spinnerTimer:is_closing())

    package.loaded["cmake-tools.notification"] = {
      new = function(_, kind)
        local instance = Notification:new(kind)
        table.insert(created_timers, instance.spinnerTimer)
        return instance
      end,
    }
    package.loaded["cmake-tools.runners"] = {
      fake = {
        run = function(_, _, _, _, _, _, on_exit)
          on_exit(0)
        end,
      },
    }
    package.loaded["cmake-tools.executors"] = { fake = {} }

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

    assert.is_true(completed:is_ok())
    assert.equals(2, #created_timers)
    assert.is_true(created_timers[2]:is_closing())
    assert.is_true(#messages >= 2)
  end)
end)
