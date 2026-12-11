describe("process cancellation and reentry", function()
  local dir
  local cmake
  local utils
  local opts

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile(
      { "cmake_minimum_required(VERSION 3.15)", "project(fixture NONE)" },
      dir .. "/CMakeLists.txt"
    )
    cmake = require("cmake-tools")
    utils = require("cmake-tools.utils")
    cmake.setup({
      cmake_use_preset = false,
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
    })
    cmake.get_config().cwd = dir
    opts = cmake.get_config().executor
  end)

  after_each(function()
    require("cmake-tools.quickfix").stop(opts.opts)
    vim.cmd("silent! cclose")
    vim.fn.delete(dir, "rf")
  end)

  it("rejects a concurrent configure while an executor job is active", function()
    local completed
    utils.execute("cmake", "", {}, { "-E", "sleep", "2" }, dir, opts, function(value)
      completed = value
    end)
    assert.is_true(utils.has_active_job(opts, opts))
    local rejected
    cmake.generate({ fargs = {} }, function(value)
      rejected = value
    end)
    assert.is_not_nil(rejected)
    assert.equals(require("cmake-tools.types").ANOTHER_JOB_RUNNING, rejected.code)
    assert.is_true(vim.wait(10000, function()
      return completed ~= nil
    end, 20))
    assert.is_true(completed:is_ok())
  end)

  it("stops a real quickfix process and accepts a subsequent task", function()
    local result
    local calls = 0
    utils.execute("cmake", "", {}, { "-E", "sleep", "20" }, dir, opts, function(value)
      calls = calls + 1
      result = value
    end)
    assert.is_true(utils.has_active_job(opts, opts))
    cmake.stop_executor()
    assert.is_true(vim.wait(10000, function()
      return result ~= nil
    end, 20))
    assert.is_false(result:is_ok())
    assert.equals(1, calls)
    assert.is_false(utils.has_active_job(opts, opts))
    result = nil
    utils.execute("cmake", "", {}, { "-E", "true" }, dir, opts, function(value)
      calls = calls + 1
      result = value
    end)
    assert.is_true(vim.wait(10000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok())
    assert.equals(2, calls)
  end)

  it("cancels an actual configure while CMake is evaluating its project", function()
    vim.fn.writefile({
      "cmake_minimum_required(VERSION 3.15)",
      "project(fixture NONE)",
      'file(WRITE "${CMAKE_BINARY_DIR}/entered" "started")',
      'execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep 20)',
    }, dir .. "/CMakeLists.txt")
    local config = cmake.get_config()
    config:update_build_dir(dir .. "/build", dir .. "/build")
    config.base_settings.generate_options = { "-G", "Ninja" }
    local completed
    local count = 0
    cmake.generate({ fargs = {} }, function(value)
      count = count + 1
      completed = value
    end)
    assert.is_true(vim.wait(10000, function()
      return vim.fn.filereadable(dir .. "/build/entered") == 1
    end, 20))
    cmake.stop_executor()
    assert.is_true(vim.wait(10000, function()
      return completed ~= nil
    end, 20))
    assert.is_false(completed:is_ok())
    assert.equals(1, count)
    assert.is_false(utils.has_active_job(opts, opts))
  end)
end)
