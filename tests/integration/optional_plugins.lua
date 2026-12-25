local root = vim.fn.getcwd()
for _, name in ipairs({
  "plenary.nvim", -- transitive dependency of pinned telescope.nvim
  "toggleterm.nvim",
  "overseer.nvim",
  "vimux",
  "telescope.nvim",
  "nvim-dap",
  "nvim-notify",
}) do
  local path = root .. "/deps/" .. name
  assert.equals(1, vim.fn.isdirectory(path), "Run scripts/test-plugin-deps: " .. name)
  vim.opt.runtimepath:append(path)
end

describe("real optional process adapters", function()
  local dir

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
  end)

  after_each(function()
    vim.fn.delete(dir, "rf")
  end)

  local function run(adapter, args, opts)
    local code
    adapter.run("cmake", "", {}, args, dir, opts, function(value)
      code = value
    end, function() end)
    assert.is_true(vim.wait(15000, function()
      return code ~= nil
    end, 20))
    return code
  end

  it("runs actual Toggleterm jobs and permits a successive job after exit", function()
    require("toggleterm").setup({})
    local adapter = require("cmake-tools.toggleterm")
    local opts = {
      direction = "horizontal",
      singleton = true,
      close_on_exit = false,
      auto_focus = false,
    }
    assert.is_true(adapter.is_installed())
    assert.equals(0, run(adapter, { "-E", "true" }, opts))
    assert.is_false(adapter.has_active_job(opts))
    assert.equals(1, run(adapter, { "-E", "false" }, opts))
    assert.is_false(adapter.has_active_job(opts))
    adapter.close(opts)
  end)

  it("runs actual Overseer tasks and reports the exit code", function()
    require("overseer").setup({ dap = false, output = { use_terminal = false } })
    local adapter = require("cmake-tools.overseer")
    local opts = { new_task_opts = { components = { "on_exit_set_status" } } }
    assert.is_true(adapter.is_installed())
    assert.equals(0, run(adapter, { "-E", "true" }, opts))
    assert.equals(1, run(adapter, { "-E", "false" }, opts))
    assert.is_false(adapter.has_active_job(opts))
  end)

  it("stops Toggleterm and Overseer processes and permits subsequent tasks", function()
    require("toggleterm").setup({})
    require("overseer").setup({ dap = false, output = { use_terminal = false } })
    local cases = {
      {
        adapter = require("cmake-tools.toggleterm"),
        opts = {
          direction = "horizontal",
          singleton = true,
          close_on_exit = false,
          auto_focus = false,
        },
      },
      {
        adapter = require("cmake-tools.overseer"),
        opts = { new_task_opts = { components = { "on_exit_set_status" } } },
      },
    }
    for _, case in ipairs(cases) do
      local code
      local count = 0
      case.adapter.run("cmake", "", {}, { "-E", "sleep", "20" }, dir, case.opts, function(value)
        count = count + 1
        code = value
      end, function() end)
      assert.is_true(case.adapter.has_active_job(case.opts))
      case.adapter.stop(case.opts)
      assert.is_true(vim.wait(10000, function()
        return code ~= nil
      end, 20))
      assert.not_equals(0, code)
      assert.equals(1, count)
      assert.is_false(case.adapter.has_active_job(case.opts))
      assert.equals(0, run(case.adapter, { "-E", "true" }, case.opts))
    end
  end)

  it("executes a command through the real Vimux and an isolated tmux server", function()
    vim.cmd("runtime plugin/vimux.vim")
    local socket = dir .. "/tmux.sock"
    local prefix = { "tmux", "-S", socket }
    local args = vim.deepcopy(prefix)
    vim.list_extend(args, { "new-session", "-d", "-s", "fixture", "-P", "-F", "#{pane_id}" })
    local pane = vim.trim(vim.fn.system(args))
    assert.equals(0, vim.v.shell_error, pane)
    local tmux = vim.env.TMUX
    vim.env.TMUX = socket .. ",0,0"
    vim.g.VimuxTmuxCommand = "tmux -S " .. vim.fn.shellescape(socket)
    vim.g.VimuxRunnerIndex = pane
    local adapter = require("cmake-tools.vimux")
    local ok, err = pcall(function()
      local code
      adapter.run("cmake", "", {}, { "-E", "touch", "observed.txt" }, dir, {}, function(value)
        code = value
      end, function() end)
      assert.equals(0, code)
      assert.is_true(vim.wait(10000, function()
        return vim.fn.filereadable(dir .. "/observed.txt") == 1
      end, 20))
      adapter.run("cmake", "", {}, { "-E", "sleep", "20" }, dir, {}, function() end, function() end)
      -- Wait for the command to start in the pane before interrupting it.
      local function current_command()
        local args = { "tmux", "-S", socket, "display-message", "-p", "-t", pane }
        table.insert(args, "#{pane_current_command}")
        return vim.trim(vim.fn.system(args))
      end
      assert.is_true(vim.wait(5000, function()
        return current_command() == "cmake"
      end, 50))
      adapter.stop({})
      assert.is_true(vim.wait(5000, function()
        return current_command() ~= "cmake"
      end, 50))
    end)
    vim.list_extend(prefix, { "kill-server" })
    vim.fn.system(prefix)
    vim.env.TMUX = tmux
    vim.g.VimuxRunnerIndex = nil
    vim.g.VimuxTmuxCommand = nil
    assert.is_true(ok, err)
  end)
end)

describe("real optional UI and debug integration", function()
  local dir
  local cmake

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "CMakeLists.txt", "main.c" }) do
      local lines = vim.fn.readfile(root .. "/tests/fixtures/basic/" .. name)
      vim.fn.writefile(lines, dir .. "/" .. name)
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = { "-G", "Ninja" },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "none" },
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
      cmake_dap_configuration = { type = "fixture", request = "launch", name = "Fixture" },
    })
    local result
    cmake.generate({ fargs = {} }, function(value)
      result = value
    end)
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok(), result.message)
  end)

  after_each(function()
    vim.cmd("silent! cclose")
    vim.cmd("enew!")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("loads the actual Telescope extension and opens a source picker", function()
    local telescope = require("telescope")
    telescope.setup({ defaults = { previewer = false } })
    cmake.register_telescope_function()
    assert.is_function(telescope.extensions.cmake_tools.sources)
    assert.is_function(telescope.extensions.cmake_tools.cmake_files)
    assert.is_function(telescope.extensions.cmake_tools.cmake_tools)
    telescope.extensions.cmake_tools.sources({ previewer = false })
    local buf = vim.api.nvim_get_current_buf()
    local picker = require("telescope.actions.state").get_current_picker(buf)
    assert.is_not_nil(picker)
    assert.equals("CMake - Source Files", picker.prompt_title)
    require("telescope.actions").close(buf)
  end)

  it(
    "launches through actual nvim-dap and delivers the executable and argument boundaries",
    function()
      local dap = require("dap")
      local observed = dir .. "/launch.json"
      dap.adapters.fixture = {
        type = "executable",
        command = "python3",
        args = { root .. "/tests/fixtures/dap_adapter.py", observed },
      }
      cmake.debug({ target = "app", args = { "two words", "second" } })
      assert.is_true(vim.wait(30000, function()
        return vim.fn.filereadable(observed) == 1
      end, 20))
      local launch = vim.json.decode(table.concat(vim.fn.readfile(observed), "\n"))
      assert.equals(dir .. "/build/app", launch.program)
      assert.same({ "two words", "second" }, launch.args)
      assert.is_true(vim.wait(10000, function()
        return dap.session() == nil
      end, 20))
    end
  )

  it("renders through actual nvim-notify and stops the progress timer", function()
    local notify = require("notify")
    notify.setup({ stages = "static" })
    notify.clear_history()
    local Notification = require("cmake-tools.notification")
    Notification.setup({
      runner = { enabled = true },
      executor = { enabled = true },
      spinner = { ".", "o", "O" },
      refresh_rate_ms = 10,
    })
    local notification = Notification:new("executor")
    notification:notify("fixture", "info")
    -- nvim-notify schedules calls made during startup and returns no record immediately.
    assert.is_true(vim.wait(5000, function()
      return #notify.history({ include_hidden = true }) > 0
    end, 20))
    local record = notify.history({ include_hidden = true })[1]
    assert.same({ "fixture" }, record.message)
    assert.equals("CMakeTools", record.title[1])
    notification:startSpinner()
    assert.is_true(notification.spinnerRunning)
    notification:stopSpinner()
    assert.is_false(notification.spinnerRunning)
    notification.spinnerTimer:close()
    require("notify").dismiss({ silent = true, pending = true })
  end)
end)
