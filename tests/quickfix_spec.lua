describe("quickfix parsing and options", function()
  local root = vim.fn.getcwd()
  local dir
  local quickfix
  local saved_efm

  local function canonical(path)
    local resolved = vim.uv.fs_realpath(path) or path
    local normalized = vim.fs.normalize(resolved)
    if vim.fn.has("win32") == 1 then
      normalized = normalized:lower()
    end
    return normalized
  end

  local function has_qf_window()
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local buf = vim.api.nvim_win_get_buf(win)
      if vim.bo[buf].buftype == "quickfix" then
        return true
      end
    end
    return false
  end

  local function run_script(lines, opts)
    local script = dir .. "/emit_" .. tostring(vim.uv.hrtime()) .. ".lua"
    vim.fn.writefile(lines, script)
    local exit_code
    quickfix.run(vim.v.progpath, "", {}, { "-l", script }, dir, opts, function(code)
      exit_code = code
    end, function() end)
    assert.is_true(
      vim.wait(10000, function()
        return exit_code ~= nil
      end, 20),
      "quickfix job timed out"
    )
    return exit_code
  end

  local function find_valid_items(qf_id)
    local info = qf_id and vim.fn.getqflist({ id = qf_id, items = 0 })
      or vim.fn.getqflist({ items = 0 })
    local valid = {}
    for _, item in ipairs(info.items or {}) do
      if item.valid == 1 then
        table.insert(valid, item)
      end
    end
    return valid
  end

  before_each(function()
    saved_efm = vim.o.errorformat
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    quickfix = require("cmake-tools.quickfix")
    vim.cmd("silent! cclose")
    vim.fn.setqflist({}, "f")
  end)

  after_each(function()
    quickfix.stop({})
    vim.cmd("silent! cclose")
    vim.fn.setqflist({}, "f")
    vim.o.errorformat = saved_efm
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("strips ANSI color and control sequences so compiler errors parse into valid items", function()
    local src = dir .. "/main.cpp"
    vim.fn.writefile({ "int main() { return x; }" }, src)

    local code = run_script({
      [[io.stderr:write("\27[1mmain.cpp:1:21: \27[0m\27[0;1;31merror: \27[0m\27[1muse of undeclared identifier 'x'\27[0m\r\n")]],
      [[io.stderr:write("\27[1m\27]8;;https://gcc.gnu.org/onlinedocs/\27\\main.cpp:1:12: \27]8;;\27\\\27[0;1;35mwarning: \27[0munused parameter\27[K\n")]],
      "os.exit(1)",
    }, {
      show = "only_on_error",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = true,
      efm = {
        "%f:%l:%c: %trror: %m",
        "%f:%l:%c: %tarning: %m",
      },
    })

    assert.equals(1, code)
    assert.is_true(has_qf_window())
    local valid = find_valid_items()
    assert.equals(2, #valid)

    assert.equals(canonical(src), canonical(vim.api.nvim_buf_get_name(valid[1].bufnr)))
    assert.equals(1, valid[1].lnum)
    assert.equals(21, valid[1].col)
    assert.equals("e", valid[1].type)
    assert.equals("use of undeclared identifier 'x'", valid[1].text)
    assert.is_nil(valid[1].text:find("\27", 1, true))

    assert.equals(canonical(src), canonical(vim.api.nvim_buf_get_name(valid[2].bufnr)))
    assert.equals(1, valid[2].lnum)
    assert.equals(12, valid[2].col)
    assert.equals("w", valid[2].type)
    assert.equals("unused parameter", valid[2].text)
    assert.is_nil(valid[2].text:find("\27", 1, true))
  end)

  it("applies local efm string and string list without modifying global errorformat", function()
    local src = dir .. "/widget.cpp"
    vim.fn.writefile({ "void f() {}" }, src)

    local sentinel_global_efm = "GLOBAL_ONLY|%f|%l|%m"
    vim.o.errorformat = sentinel_global_efm

    -- String efm
    local code = run_script({
      'io.stderr:write("CUSTOM_ERR|widget.cpp|4|9|broken symbol\\n")',
      "os.exit(1)",
    }, {
      show = "only_on_error",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = true,
      efm = "CUSTOM_ERR|%f|%l|%c|%m",
    })
    assert.equals(1, code)
    assert.equals(sentinel_global_efm, vim.o.errorformat)
    local valid = find_valid_items()
    assert.equals(1, #valid)
    assert.equals(canonical(src), canonical(vim.api.nvim_buf_get_name(valid[1].bufnr)))
    assert.equals(4, valid[1].lnum)
    assert.equals(9, valid[1].col)
    assert.equals("broken symbol", valid[1].text)

    -- Array efm
    code = run_script({
      'io.stderr:write("MSVC_A|widget.cpp|2|3|first match\\n")',
      'io.stderr:write("MSVC_B|widget.cpp|7|1|second match\\n")',
      "os.exit(1)",
    }, {
      show = "only_on_error",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = true,
      efm = {
        "MSVC_A|%f|%l|%c|%m",
        "MSVC_B|%f|%l|%c|%m",
      },
    })
    assert.equals(1, code)
    assert.equals(sentinel_global_efm, vim.o.errorformat)
    valid = find_valid_items()
    assert.equals(2, #valid)
    assert.equals(2, valid[1].lnum)
    assert.equals(3, valid[1].col)
    assert.equals("first match", valid[1].text)
    assert.equals(7, valid[2].lnum)
    assert.equals(1, valid[2].col)
    assert.equals("second match", valid[2].text)

    -- Fallback to global errorformat when efm is nil or empty
    for _, fallback_efm in ipairs({ false, "", {} }) do
      local efm_opt = fallback_efm ~= false and fallback_efm or nil
      code = run_script({
        'io.stderr:write("GLOBAL_ONLY|widget.cpp|11|global match\\n")',
        "os.exit(1)",
      }, {
        show = "only_on_error",
        position = "belowright",
        size = 10,
        encoding = "utf-8",
        auto_close_when_success = true,
        efm = efm_opt,
      })
      assert.equals(1, code)
      assert.equals(sentinel_global_efm, vim.o.errorformat)
      valid = find_valid_items()
      assert.equals(1, #valid)
      assert.equals(11, valid[1].lnum)
      assert.equals("global match", valid[1].text)
    end
  end)

  it("parses multiline %E/%C/%Z blocks and %D/%X directory stacks on exit", function()
    local cmake_file = dir .. "/CMakeLists.txt"
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, cmake_file)

    -- Multiline %E/%C/%Z block
    local code = run_script({
      'io.stderr:write("CMake Error at CMakeLists.txt:12 (add_executable):\\n")',
      'io.stderr:write("  Cannot find source file:\\n")',
      'io.stderr:write("  missing.cpp\\n")',
      'io.stderr:write("Call Stack (most recent call first):\\n")',
      'io.stderr:write("  CMakeLists.txt:12\\n")',
      "os.exit(1)",
    }, {
      show = "only_on_error",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = true,
      efm = {
        "%ECMake Error at %f:%l (%m):",
        "%C  %m",
        "%ZCall Stack (most recent call first):",
        "%-G%.%#",
      },
    })
    assert.equals(1, code)
    local valid = find_valid_items()
    assert.equals(1, #valid)
    assert.equals(canonical(cmake_file), canonical(vim.api.nvim_buf_get_name(valid[1].bufnr)))
    assert.equals(12, valid[1].lnum)
    assert.equals("E", valid[1].type)
    assert.is_truthy(valid[1].text:find("Cannot find source file:", 1, true))
    assert.is_truthy(valid[1].text:find("missing.cpp", 1, true))

    -- %D/%X Entering/Leaving directory stack resolving relative path
    local subdir = dir .. "/nested/sub"
    vim.fn.mkdir(subdir, "p")
    local nested_src = subdir .. "/inner.c"
    vim.fn.writefile({ "int bad = ;" }, nested_src)
    local norm_subdir = vim.fs.normalize(subdir)

    code = run_script({
      string.format("io.stdout:write(\"make[1]: Entering directory '%s'\\n\")", norm_subdir),
      'io.stdout:write("\\27[1minner.c:1:11: \\27[0;1;31merror: \\27[0mexpected expression\\n")',
      string.format("io.stdout:write(\"make[1]: Leaving directory '%s'\\n\")", norm_subdir),
      "os.exit(1)",
    }, {
      show = "only_on_error",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = true,
      efm = {
        "%D%*\\a[%*\\d]: Entering directory '%f'",
        "%X%*\\a[%*\\d]: Leaving directory '%f'",
        "%f:%l:%c: %trror: %m",
      },
    })
    assert.equals(1, code)
    valid = find_valid_items()
    assert.equals(1, #valid)
    assert.equals(canonical(nested_src), canonical(vim.api.nvim_buf_get_name(valid[1].bufnr)))
    assert.equals(1, valid[1].lnum)
    assert.equals(11, valid[1].col)
    assert.equals("e", valid[1].type)
    assert.equals("expected expression", valid[1].text)
  end)

  it("preserves show, auto_close_when_success, empty output, and non-utf-8 encoding", function()
    -- show = "always" with auto_close_when_success = true closes on success
    local code = run_script({ "os.exit(0)" }, {
      show = "always",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = true,
    })
    assert.equals(0, code)
    assert.is_false(has_qf_window())
    local items = vim.fn.getqflist()
    assert.is_true(vim.tbl_contains(
      vim.tbl_map(function(item)
        return item.text
      end, items),
      "Exited with code 0"
    ))

    -- show = "always" with auto_close_when_success = false stays open on success
    code = run_script({ "os.exit(0)" }, {
      show = "always",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = false,
    })
    assert.equals(0, code)
    assert.is_true(has_qf_window())
    vim.cmd("silent! cclose")

    -- show = "only_on_error" stays closed on success
    code = run_script({ "os.exit(0)" }, {
      show = "only_on_error",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = false,
    })
    assert.equals(0, code)
    assert.is_false(has_qf_window())

    -- Non-UTF-8 encoding (latin1) + ANSI stripping
    local latin_file = dir .. "/café.c"
    vim.fn.writefile({ "int x = ;" }, latin_file)
    code = run_script({
      'io.stderr:write("\\27[1mcaf\\233.c:1:9: \\27[0;1;31merror: \\27[0mbad caf\\233\\n")',
      "os.exit(1)",
    }, {
      show = "only_on_error",
      position = "belowright",
      size = 10,
      encoding = "latin1",
      auto_close_when_success = true,
      efm = "%f:%l:%c: %trror: %m",
    })
    assert.equals(1, code)
    local valid = find_valid_items()
    assert.equals(1, #valid)
    assert.equals(canonical(latin_file), canonical(vim.api.nvim_buf_get_name(valid[1].bufnr)))
    assert.equals(1, valid[1].lnum)
    assert.equals(9, valid[1].col)
    assert.equals("bad café", valid[1].text)
  end)

  it("updates only its own quickfix list without overwriting a newer user list", function()
    local src = dir .. "/target.c"
    vim.fn.writefile({ "int main() { return 0; }" }, src)
    local ready_file = vim.fs.normalize(dir .. "/ready")
    local release_file = vim.fs.normalize(dir .. "/release")
    local script = dir .. "/wait_emit.lua"

    vim.fn.writefile({
      string.format("local f = assert(io.open(%q, 'w'))", ready_file),
      "f:write('ready')",
      "f:close()",
      string.format("while vim.uv.fs_stat(%q) == nil do vim.uv.sleep(20) end", release_file),
      'io.stderr:write("\\27[1mtarget.c:1:5: \\27[0;1;31merror: \\27[0mlate build failure\\n")',
      "os.exit(1)",
    }, script)

    local exit_code
    quickfix.run(vim.v.progpath, "", {}, { "-l", script }, dir, {
      show = "only_on_error",
      position = "belowright",
      size = 10,
      encoding = "utf-8",
      auto_close_when_success = true,
      efm = "%f:%l:%c: %trror: %m",
    }, function(code)
      exit_code = code
    end, function() end)

    local build_qf_id = vim.fn.getqflist({ id = 0 }).id
    assert.is_true(build_qf_id > 0)
    assert.is_true(
      vim.wait(10000, function()
        return vim.fn.filereadable(ready_file) == 1
      end, 20),
      "worker did not reach ready state"
    )

    -- User creates a separate quickfix list while the build is still running.
    vim.fn.setqflist({}, " ", {
      title = "user grep list",
      lines = { "target.c:1:1: user note" },
    })
    local user_qf_id = vim.fn.getqflist({ id = 0 }).id
    assert.not_equals(build_qf_id, user_qf_id)

    -- Release the background build job.
    vim.fn.writefile({ "go" }, release_file)
    assert.is_true(
      vim.wait(10000, function()
        return exit_code ~= nil
      end, 20),
      "background quickfix job timed out"
    )
    assert.equals(1, exit_code)

    -- User's quickfix list must remain active and completely untouched.
    local active = vim.fn.getqflist({ id = 0, title = 0, items = 0 })
    assert.equals(user_qf_id, active.id)
    assert.equals("user grep list", active.title)
    assert.equals(1, #active.items)
    assert.is_truthy(active.items[1].text:find("user note", 1, true))

    -- Build's own quickfix list must contain the parsed error.
    local build_valid = find_valid_items(build_qf_id)
    assert.equals(1, #build_valid)
    assert.equals(canonical(src), canonical(vim.api.nvim_buf_get_name(build_valid[1].bufnr)))
    assert.equals(1, build_valid[1].lnum)
    assert.equals(5, build_valid[1].col)
    assert.equals("late build failure", build_valid[1].text)
  end)

  it("wires quickfix efm option through cmake.setup for executor and runner", function()
    local cmake = require("cmake-tools")
    local const = require("cmake-tools.const")

    cmake.setup({
      cmake_use_preset = false,
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_executor = {
        name = "quickfix",
        opts = { efm = "%f:%l:%c: %trror: %m" },
      },
      cmake_runner = {
        name = "quickfix",
        opts = { efm = { "RUN_ERR|%f|%l|%m", "RUN_WARN|%f|%l|%m" } },
      },
    })
    assert.equals("%f:%l:%c: %trror: %m", const.cmake_executor.opts.efm)
    assert.same({ "RUN_ERR|%f|%l|%m", "RUN_WARN|%f|%l|%m" }, const.cmake_runner.opts.efm)

    cmake.setup({
      cmake_use_preset = false,
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
    assert.is_nil(const.cmake_executor.opts.efm)
    assert.is_nil(const.cmake_runner.default_opts.quickfix.efm)
  end)

  it("parses real CMake build compiler diagnostics with ANSI colors enabled", function()
    assert.equals(1, vim.fn.executable("cmake"), "cmake is required")
    assert.equals(1, vim.fn.executable("ninja"), "ninja is required")

    local src = dir .. "/broken.c"
    vim.fn.writefile({
      "cmake_minimum_required(VERSION 3.15)",
      "project(qf_diag C)",
      "set(CMAKE_COLOR_DIAGNOSTICS ON)",
      "add_executable(broken broken.c)",
    }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({
      "int main(void) {",
      "  return undeclared_symbol_xyz;",
      "}",
    }, src)

    local is_windows = vim.fn.has("win32") == 1
    local gen_opts = { "-G", "Ninja" }
    local efm
    if is_windows then
      efm = {
        "\\ %#%f(%l\\,%c):\\ %m",
        "\\ %#%f(%l):\\ %trror\\ %m",
        "\\ %#%f(%l):\\ %tarning\\ %m",
        "%f:%l:%c: %trror: %m",
      }
    else
      efm = {
        "%f:%l:%c: %trror: %m",
        "%f:%l:%c: %tarning: %m",
      }
    end

    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = gen_opts,
      cmake_compile_commands_options = { action = "none" },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_executor = {
        name = "quickfix",
        opts = { show = "only_on_error", efm = efm },
      },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
    })
    cmake.get_config().base_settings.env = { CLICOLOR_FORCE = "1" }

    local result
    cmake.build({ target = "broken" }, function(value)
      result = value
    end)
    assert.is_true(
      vim.wait(30000, function()
        return result ~= nil
      end, 20),
      "CMake build timed out"
    )
    assert.is_false(result:is_ok())

    local valid = find_valid_items()
    local matched
    for _, item in ipairs(valid) do
      if
        item.bufnr > 0
        and canonical(vim.api.nvim_buf_get_name(item.bufnr)) == canonical(src)
        and item.lnum == 2
      then
        matched = item
        break
      end
    end
    assert.is_not_nil(matched, "expected compiler error at broken.c:2 in quickfix list")
    assert.is_nil(matched.text:find("\27", 1, true))
  end)
end)
