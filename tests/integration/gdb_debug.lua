describe("real GDB debug adapter integration", function()
  it("builds a C executable and stops at a source breakpoint via CMakeDebug", function()
    local root = vim.fn.getcwd()
    vim.opt.runtimepath:append(root .. "/deps/nvim-dap")
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "CMakeLists.txt", "main.c" }) do
      vim.fn.writefile(
        vim.fn.readfile(root .. "/tests/fixtures/basic/" .. name),
        dir .. "/" .. name
      )
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))
    local cmake = require("cmake-tools")
    local dap = require("dap")
    dap.adapters.gdb = { type = "executable", command = "gdb", args = { "-i", "dap" } }
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = { "-G", "Ninja" },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "none" },
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
      cmake_dap_configuration = { type = "gdb", request = "launch", name = "GDB" },
    })
    local result
    cmake.generate({ fargs = {} }, function(value)
      result = value
    end)
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok(), result.message)
    vim.api.nvim_win_set_cursor(0, { 4, 0 })
    dap.set_breakpoint()
    local stopped
    dap.listeners.after.event_stopped.fixture = function(_, body)
      stopped = body
    end
    local ok, err = pcall(function()
      cmake.debug({ target = "app" })
      assert.is_true(
        vim.wait(30000, function()
          return stopped ~= nil
        end, 20),
        "GDB never stopped"
      )
      assert.equals("breakpoint", stopped.reason)
      assert.is_true(vim.wait(10000, function()
        local session = dap.session()
        return session and session.current_frame ~= nil
      end, 20))
      assert.equals(4, dap.session().current_frame.line)
      dap.continue()
      assert.is_true(vim.wait(10000, function()
        return dap.session() == nil
      end, 20))
    end)
    dap.listeners.after.event_stopped.fixture = nil
    dap.clear_breakpoints()
    if dap.session() then
      dap.terminate()
    end
    vim.cmd("enew!")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
    assert.is_true(ok, err)
  end)
end)
