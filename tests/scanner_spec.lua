describe("kit scanner", function()
  local osys = require("cmake-tools.osys")
  local root = vim.fn.getcwd()
  local dir
  local original_path
  local original_notify
  local stub_exe

  local function exe_name(name)
    if osys.iswin32 and not name:lower():match("%.exe$") then
      return name .. ".exe"
    end
    return name
  end

  local function ensure_windows_stub()
    if not osys.iswin32 then
      return nil
    end
    if stub_exe and vim.fn.filereadable(stub_exe) == 1 then
      return stub_exe
    end
    local stub_dir = vim.fn.tempname()
    vim.fn.mkdir(stub_dir, "p")
    local src = vim.fs.joinpath(stub_dir, "stub.c")
    local out = vim.fs.joinpath(stub_dir, "stub.exe")
    vim.fn.writefile({
      "#include <windows.h>",
      "#include <stdio.h>",
      "int main(void) {",
      "  char exe[MAX_PATH];",
      "  char path[MAX_PATH + 16];",
      "  char buf[4096];",
      "  DWORD len = GetModuleFileNameA(NULL, exe, MAX_PATH);",
      "  if (len == 0 || len >= MAX_PATH) return 1;",
      '  snprintf(path, sizeof(path), "%s.out", exe);',
      '  FILE *f = fopen(path, "rb");',
      "  if (f) {",
      "    size_t n;",
      "    while ((n = fread(buf, 1, sizeof(buf), f)) > 0) fwrite(buf, 1, n, stdout);",
      "    fclose(f);",
      "  }",
      '  snprintf(path, sizeof(path), "%s.rc", exe);',
      "  int rc = 0;",
      '  f = fopen(path, "r");',
      '  if (f) { fscanf(f, "%d", &rc); fclose(f); }',
      "  return rc;",
      "}",
    }, src)
    local proc = vim.system({ "cl", "/nologo", "/Fe:" .. out, src }, {
      cwd = stub_dir,
      text = true,
    })
    local res = proc:wait()
    assert.equals(0, res.code, (res.stdout or "") .. "\n" .. (res.stderr or ""))
    stub_exe = out
    return stub_exe
  end

  local function make_fake_compiler(bin_dir, name, version_output, exit_code)
    vim.fn.mkdir(bin_dir, "p")
    local filename = exe_name(name)
    local full_path = vim.fs.joinpath(bin_dir, filename)
    local rc = exit_code or 0
    if osys.iswin32 then
      local stub = ensure_windows_stub()
      local ok, err = vim.uv.fs_copyfile(stub, full_path)
      assert.is_true(ok == true, err)
      local out_lines = vim.split(version_output or "", "\n", { plain = true })
      vim.fn.writefile(out_lines, full_path .. ".out")
      vim.fn.writefile({ tostring(rc) }, full_path .. ".rc")
    else
      local lines = { "#!/bin/sh" }
      if version_output and version_output ~= "" then
        for _, line in ipairs(vim.split(version_output, "\n", { plain = true })) do
          local escaped = line:gsub("'", "'\\''")
          table.insert(lines, "printf '%s\\n' '" .. escaped .. "'")
        end
      end
      table.insert(lines, "exit " .. tostring(rc))
      vim.fn.writefile(lines, full_path)
      local ok, err = vim.uv.fs_chmod(full_path, tonumber("755", 8))
      assert.is_true(ok == true, err)
    end
    return vim.fs.normalize(full_path)
  end

  local function join_path(dirs)
    local sep = osys.iswin32 and ";" or ":"
    return table.concat(dirs, sep)
  end

  local function wait_scan(fn)
    local result
    fn(function(res)
      result = res
    end)
    assert.is_true(vim.wait(10000, function()
      return result ~= nil
    end, 20))
    return result
  end

  local function read_kits(path)
    local content = table.concat(vim.fn.readfile(path), "\n")
    return vim.json.decode(content)
  end

  local function find_kit(kit_list, name)
    for _, item in ipairs(kit_list) do
      if item.name == name then
        return item
      end
    end
    return nil
  end

  before_each(function()
    dir = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(dir, "p")
    original_path = vim.env.PATH
    original_notify = vim.notify
    vim.notify = function() end
  end)

  after_each(function()
    vim.env.PATH = original_path
    vim.notify = original_notify
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it(
    "discovers versioned, cross, C-only, and Apple Clang compilers while skipping wrappers and failing shims",
    function()
      local scanner = require("cmake-tools.scanner")
      local kits_mod = require("cmake-tools.kits")
      local bin1 = vim.fs.joinpath(dir, "bin1")
      local bin2 = vim.fs.joinpath(dir, "bin2")

      local gcc14_c = make_fake_compiler(bin1, "gcc-14", "gcc-14 (Homebrew GCC 14.2.0_1) 14.2.0")
      local gcc14_cxx = make_fake_compiler(bin1, "g++-14", "g++-14 (Homebrew GCC 14.2.0_1) 14.2.0")
      local clang18_c =
        make_fake_compiler(bin1, "clang-18", "Ubuntu clang version 18.1.3 (1ubuntu1)")
      local clang18_cxx =
        make_fake_compiler(bin1, "clang++-18", "Ubuntu clang version 18.1.3 (1ubuntu1)")
      local arm_c = make_fake_compiler(
        bin1,
        "arm-none-eabi-gcc",
        "arm-none-eabi-gcc (Arm GNU Toolchain 13.2.Rel1 (Build arm-13.7)) 13.2.1 20231009"
      )
      local arm_cxx = make_fake_compiler(
        bin1,
        "arm-none-eabi-g++",
        "arm-none-eabi-g++ (Arm GNU Toolchain 13.2.Rel1 (Build arm-13.7)) 13.2.1 20231009"
      )
      local c_only_c =
        make_fake_compiler(bin1, "riscv64-unknown-elf-gcc", "riscv64-unknown-elf-gcc (GCC) 13.2")
      local apple_gcc = make_fake_compiler(
        bin2,
        "gcc",
        "Apple clang version 16.0.0 (clang-1600.0.26.4)\nTarget: arm64-apple-darwin24.0.0"
      )
      local apple_gxx = make_fake_compiler(
        bin2,
        "g++",
        "Apple clang version 16.0.0 (clang-1600.0.26.4)\nTarget: arm64-apple-darwin24.0.0"
      )
      -- Broken shim exiting non-zero (e.g. macOS missing CLT) must be skipped.
      make_fake_compiler(bin2, "clang", "xcode-select: note: no developer tools were found", 1)
      -- Wrapper scripts and non-compiler tools must be ignored.
      make_fake_compiler(bin1, "c89-gcc", "gcc (Ubuntu 13.2.0) 13.2.0")
      make_fake_compiler(bin1, "c99-gcc", "gcc (Ubuntu 13.2.0) 13.2.0")
      make_fake_compiler(bin1, "musl-gcc", "gcc (Ubuntu 13.2.0) 13.2.0")
      make_fake_compiler(bin1, "gcc-ar", "GNU ar 2.40")
      make_fake_compiler(bin1, "clang-format", "clang-format version 18.1.3")
      -- C++ companion in a different directory must NOT be paired with C-only compiler in bin1.
      make_fake_compiler(bin2, "riscv64-unknown-elf-g++", "riscv64-unknown-elf-g++ (GCC) 13.2")

      local non_dir_file = vim.fs.joinpath(dir, "not_a_dir")
      vim.fn.writefile({ "plain file" }, non_dir_file)

      vim.env.PATH = join_path({
        "",
        vim.fs.joinpath(dir, "missing_dir"),
        non_dir_file,
        bin1,
        bin2,
        "",
      })

      local out_path = vim.fs.joinpath(dir, "nested", "cmake-kits.json")
      local result = wait_scan(function(cb)
        scanner.scan_for_kits(out_path, cb)
      end)

      assert.is_true(result:is_ok(), result.message)
      assert.equals(1, vim.fn.filereadable(out_path))

      -- No leftover temporary files in output directory.
      local siblings = vim.fn.readdir(vim.fs.dirname(out_path))
      assert.same({ "cmake-kits.json" }, siblings)

      local parsed = kits_mod.parse(out_path, dir)
      assert.is_not_nil(parsed)
      assert.equals(5, #parsed)

      local k_gcc14 = find_kit(parsed, "GCC 14.2.0")
      assert.is_not_nil(k_gcc14)
      assert.equals(gcc14_c, vim.fs.normalize(k_gcc14.compilers.C))
      assert.equals(gcc14_cxx, vim.fs.normalize(k_gcc14.compilers.CXX))
      assert.is_nil(k_gcc14.linker)
      assert.is_nil(k_gcc14.toolchainFile)

      local k_clang18 = find_kit(parsed, "Clang 18.1.3")
      assert.is_not_nil(k_clang18)
      assert.equals(clang18_c, vim.fs.normalize(k_clang18.compilers.C))
      assert.equals(clang18_cxx, vim.fs.normalize(k_clang18.compilers.CXX))

      local k_arm = find_kit(parsed, "arm-none-eabi GCC 13.2.1")
      assert.is_not_nil(k_arm)
      assert.equals(arm_c, vim.fs.normalize(k_arm.compilers.C))
      assert.equals(arm_cxx, vim.fs.normalize(k_arm.compilers.CXX))

      local k_riscv = find_kit(parsed, "riscv64-unknown-elf GCC 13.2")
      assert.is_not_nil(k_riscv)
      assert.equals(c_only_c, vim.fs.normalize(k_riscv.compilers.C))
      assert.is_nil(k_riscv.compilers.CXX)

      local riscv_env_args = kits_mod.build_env_and_args(k_riscv.name, false, dir, out_path)
      assert.same({ "-DCMAKE_C_COMPILER:FILEPATH=" .. k_riscv.compilers.C }, riscv_env_args.args)

      local k_apple = find_kit(parsed, "Apple Clang 16.0.0")
      assert.is_not_nil(k_apple)
      assert.equals(apple_gcc, vim.fs.normalize(k_apple.compilers.C))
      assert.equals(apple_gxx, vim.fs.normalize(k_apple.compilers.CXX))
    end
  )

  it(
    "preserves multiple distinct compilers with the same basename in PATH order and deduplicates symlinked paths",
    function()
      local scanner = require("cmake-tools.scanner")
      local first_bin = vim.fs.joinpath(dir, "local_bin")
      local second_bin = vim.fs.joinpath(dir, "sys_bin")

      local first_gcc = make_fake_compiler(first_bin, "gcc", "gcc (GCC) 14.2.0")
      local second_gcc = make_fake_compiler(second_bin, "gcc", "gcc (GCC) 14.2.0")

      local path_dirs = { first_bin, second_bin }
      if not osys.iswin32 then
        -- Symlinked duplicate pointing to the same real binary must be deduplicated.
        local alias_bin = vim.fs.joinpath(dir, "alias_bin")
        vim.uv.fs_symlink(first_bin, alias_bin)
        table.insert(path_dirs, alias_bin)
      end
      vim.env.PATH = join_path(path_dirs)

      local out_path = vim.fs.joinpath(dir, "kits.json")
      local result = wait_scan(function(cb)
        scanner.scan_for_kits(out_path, cb)
      end)

      assert.is_true(result:is_ok(), result.message)
      local written = read_kits(out_path)
      assert.equals(2, #written)
      assert.equals(first_gcc, vim.fs.normalize(written[1].compilers.C))
      assert.equals(second_gcc, vim.fs.normalize(written[2].compilers.C))
      assert.not_equals(written[1].name, written[2].name)
      assert.is_truthy(written[1].name:find("GCC 14.2.0", 1, true))
      assert.is_truthy(written[2].name:find("GCC 14.2.0", 1, true))
    end
  )

  it("re-reads PATH dynamically on each scan without stale module cache", function()
    local scanner = require("cmake-tools.scanner")
    local bin_a = vim.fs.joinpath(dir, "env_a")
    local bin_b = vim.fs.joinpath(dir, "env_b")
    make_fake_compiler(bin_a, "gcc", "gcc (GCC) 12.3.0")
    make_fake_compiler(bin_b, "clang", "clang version 19.1.0")

    local out_path = vim.fs.joinpath(dir, "dynamic-kits.json")

    vim.env.PATH = bin_a
    local r1 = wait_scan(function(cb)
      scanner.scan_for_kits(out_path, cb)
    end)
    assert.is_true(r1:is_ok(), r1.message)
    local kits1 = read_kits(out_path)
    assert.equals(1, #kits1)
    assert.equals("GCC 12.3.0", kits1[1].name)

    vim.env.PATH = bin_b
    local r2 = wait_scan(function(cb)
      scanner.scan_for_kits(out_path, cb)
    end)
    assert.is_true(r2:is_ok(), r2.message)
    local kits2 = read_kits(out_path)
    assert.equals(1, #kits2)
    assert.equals("Clang 19.1.0", kits2[1].name)
  end)

  it(
    "preserves hand-written custom kits and custom fields on scanned kits while removing stale scanned kits",
    function()
      local scanner = require("cmake-tools.scanner")
      local bin = vim.fs.joinpath(dir, "bin")
      local gcc_c = make_fake_compiler(bin, "gcc", "gcc (GCC) 14.1.0")
      local gcc_cxx = make_fake_compiler(bin, "g++", "g++ (GCC) 14.1.0")
      vim.env.PATH = bin

      local out_path = vim.fs.joinpath(dir, "merged-kits.json")
      local existing = {
        {
          name = "My Custom Toolchain",
          generator = "Ninja",
          toolchainFile = "/opt/toolchains/arm.cmake",
          environmentVariables = { FOO = "bar" },
        },
        {
          name = "GCC 14.1.0",
          compilers = { C = "/old/path/gcc", Fortran = "/usr/bin/gfortran" },
          generator = "Ninja",
          environmentVariables = { CUSTOM_FLAG = "1" },
          environmentSetupScript = "source /opt/env.sh",
          cmakeSettings = { USE_FAST = true },
          isScanned = true,
        },
        {
          name = "Clang 15.0.0",
          compilers = { C = "/gone/bin/clang", CXX = "/gone/bin/clang++" },
          isScanned = true,
        },
      }
      vim.fn.writefile({ vim.json.encode(existing) }, out_path)

      local result = wait_scan(function(cb)
        scanner.scan_for_kits(out_path, cb)
      end)
      assert.is_true(result:is_ok(), result.message)

      local merged = read_kits(out_path)
      assert.equals(2, #merged)

      -- Hand-written custom kit preserved intact.
      local custom = find_kit(merged, "My Custom Toolchain")
      assert.is_not_nil(custom)
      assert.equals("Ninja", custom.generator)
      assert.equals("/opt/toolchains/arm.cmake", custom.toolchainFile)
      assert.same({ FOO = "bar" }, custom.environmentVariables)
      assert.is_nil(custom.isScanned)

      -- Updated scanned kit preserves user custom fields and extra language compilers.
      local refreshed = find_kit(merged, "GCC 14.1.0")
      assert.is_not_nil(refreshed)
      assert.equals(gcc_c, vim.fs.normalize(refreshed.compilers.C))
      assert.equals(gcc_cxx, vim.fs.normalize(refreshed.compilers.CXX))
      assert.equals("/usr/bin/gfortran", refreshed.compilers.Fortran)
      assert.equals("Ninja", refreshed.generator)
      assert.same({ CUSTOM_FLAG = "1" }, refreshed.environmentVariables)
      assert.equals("source /opt/env.sh", refreshed.environmentSetupScript)
      assert.same({ USE_FAST = true }, refreshed.cmakeSettings)
      assert.is_true(refreshed.isScanned)

      -- Stale scanned kit removed.
      assert.is_nil(find_kit(merged, "Clang 15.0.0"))
    end
  )

  it("refuses to overwrite a malformed existing kits JSON file", function()
    local scanner = require("cmake-tools.scanner")
    local bin = vim.fs.joinpath(dir, "bin")
    make_fake_compiler(bin, "gcc", "gcc (GCC) 14.1.0")
    vim.env.PATH = bin

    local out_path = vim.fs.joinpath(dir, "broken-kits.json")
    local raw = "{ not valid json"
    vim.fn.writefile({ raw }, out_path)

    local result = wait_scan(function(cb)
      scanner.scan_for_kits(out_path, cb)
    end)
    assert.is_false(result:is_ok())
    assert.same({ raw }, vim.fn.readfile(out_path))
  end)

  it("handles Windows PATH syntax and case-insensitive .exe compilers", function()
    local scanner = require("cmake-tools.scanner")
    local mingw_bin = vim.fs.joinpath(dir, "MinGW Bin")
    local llvm_bin = vim.fs.joinpath(dir, "LLVM")

    -- Create executable fixtures with .exe / .EXE suffixes across all platforms.
    local mingw_c =
      make_fake_compiler(mingw_bin, "x86_64-w64-mingw32-gcc.exe", "gcc (MinGW) 13.2.0")
    local mingw_cxx =
      make_fake_compiler(mingw_bin, "x86_64-w64-mingw32-g++.exe", "g++ (MinGW) 13.2.0")
    local clang_c = make_fake_compiler(llvm_bin, "CLANG-18.EXE", "clang version 18.1.8")
    local clang_cxx = make_fake_compiler(llvm_bin, "clang++-18.exe", "clang++ version 18.1.8")

    local out_path = vim.fs.joinpath(dir, "win-kits.json")
    local win_path = string.format('"%s";;%s', mingw_bin, llvm_bin)

    local result = wait_scan(function(cb)
      scanner.scan_for_kits(out_path, cb, {
        path = win_path,
        is_windows = true,
        run_command = function(cmd, on_exit)
          local target = vim.fs.normalize(cmd[1]):lower()
          if target == mingw_c:lower() then
            on_exit({
              code = 0,
              stdout = "gcc (Rev3, Built by MSYS2 project) 13.2.0\n",
              stderr = "",
            })
          elseif target == clang_c:lower() then
            on_exit({ code = 0, stdout = "clang version 18.1.8\n", stderr = "" })
          else
            on_exit({ code = 1, stdout = "", stderr = "unexpected" })
          end
        end,
      })
    end)

    assert.is_true(result:is_ok(), result.message)
    local written = read_kits(out_path)
    assert.equals(2, #written)

    local k_mingw = find_kit(written, "x86_64-w64-mingw32 GCC 13.2.0")
    assert.is_not_nil(k_mingw)
    assert.equals(mingw_c, vim.fs.normalize(k_mingw.compilers.C))
    assert.equals(mingw_cxx, vim.fs.normalize(k_mingw.compilers.CXX))

    local k_clang = find_kit(written, "Clang 18.1.8")
    assert.is_not_nil(k_clang)
    assert.equals(clang_c, vim.fs.normalize(k_clang.compilers.C))
    assert.equals(clang_cxx, vim.fs.normalize(k_clang.compilers.CXX))
  end)

  it("skips unreadable PATH directories without throwing", function()
    if osys.iswin32 or vim.uv.getuid() == 0 then
      return
    end
    local scanner = require("cmake-tools.scanner")
    local unreadable = vim.fs.joinpath(dir, "no_access")
    local good_bin = vim.fs.joinpath(dir, "good_bin")
    vim.fn.mkdir(unreadable, "p")
    make_fake_compiler(good_bin, "gcc", "gcc (GCC) 13.3.0")
    assert.is_true(vim.uv.fs_chmod(unreadable, 0) == true)

    vim.env.PATH = join_path({ unreadable, good_bin })
    local out_path = vim.fs.joinpath(dir, "perm-kits.json")
    local ok, err = pcall(function()
      local result = wait_scan(function(cb)
        scanner.scan_for_kits(out_path, cb)
      end)
      assert.is_true(result:is_ok(), result.message)
      local written = read_kits(out_path)
      assert.equals(1, #written)
      assert.equals("GCC 13.3.0", written[1].name)
    end)
    vim.uv.fs_chmod(unreadable, tonumber("755", 8))
    assert.is_true(ok, err)
  end)

  it(
    "does not auto-scan during setup and writes to default config path with guidance when cmake_kits_path is nil",
    function()
      local cmake = require("cmake-tools")
      local bin = vim.fs.joinpath(dir, "bin")
      make_fake_compiler(bin, "gcc", "gcc (GCC) 14.2.0")
      vim.env.PATH = bin

      local default_kits_path = vim.fs.normalize(
        vim.fs.joinpath(vim.fn.stdpath("config"), "cmake-tools", "cmake-kits.json")
      )
      vim.fn.delete(default_kits_path)

      cmake.setup({
        cmake_regenerate_on_save = false,
        cmake_virtual_text_support = false,
        cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
      })

      assert.is_nil(cmake.get_config().cmake_kits_path)
      assert.equals(0, vim.fn.filereadable(default_kits_path))

      local notifications = {}
      vim.notify = function(msg)
        table.insert(notifications, msg)
      end

      local result = wait_scan(function(cb)
        cmake.scan_for_kits(cb)
      end)
      assert.is_true(result:is_ok(), result.message)
      assert.equals(1, vim.fn.filereadable(default_kits_path))
      local written = read_kits(default_kits_path)
      assert.equals(1, #written)
      assert.equals("GCC 14.2.0", written[1].name)

      local combined = table.concat(notifications, "\n")
      assert.is_truthy(combined:find(default_kits_path, 1, true))
      assert.is_truthy(combined:find("cmake_kits_path", 1, true))
    end
  )

  it("expands tilde paths configured in cmake_kits_path", function()
    local cmake = require("cmake-tools")
    local bin = vim.fs.joinpath(dir, "bin")
    make_fake_compiler(bin, "clang", "clang version 18.0.0")
    vim.env.PATH = bin

    local home = vim.fs.normalize("~")
    local rel_dir = ".cmake-tools-scan-test-" .. tostring(vim.uv.hrtime())
    local tilde_path = "~/" .. rel_dir .. "/cmake-kits.json"
    local expected_path = vim.fs.normalize(vim.fs.joinpath(home, rel_dir, "cmake-kits.json"))

    local ok, err = pcall(function()
      cmake.setup({
        cmake_kits_path = tilde_path,
        cmake_regenerate_on_save = false,
        cmake_virtual_text_support = false,
        cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
      })
      local result = wait_scan(function(cb)
        cmake.scan_for_kits(cb)
      end)
      assert.is_true(result:is_ok(), result.message)
      assert.equals(1, vim.fn.filereadable(expected_path))
      local kits_mod = require("cmake-tools.kits")
      local parsed = kits_mod.parse(tilde_path, dir)
      assert.is_not_nil(parsed)
      assert.equals(1, #parsed)
      assert.equals("Clang 18.0.0", parsed[1].name)
    end)
    vim.fn.delete(vim.fs.joinpath(home, rel_dir), "rf")
    assert.is_true(ok, err)
  end)

  it(
    "handles empty PATH, directories or non-executable files named gcc, and custom kit name collisions",
    function()
      local scanner = require("cmake-tools.scanner")
      local bin = vim.fs.joinpath(dir, "bin")
      vim.fn.mkdir(vim.fs.joinpath(bin, "gcc"), "p")
      local non_exec = vim.fs.joinpath(bin, exe_name("clang"))
      vim.fn.writefile({ "not executable" }, non_exec)
      if not osys.iswin32 then
        vim.uv.fs_chmod(non_exec, tonumber("644", 8))
      end

      -- Empty/non-matching PATH writes valid JSON array [].
      vim.env.PATH = bin
      local empty_out = vim.fs.joinpath(dir, "empty-kits.json")
      local r_empty = wait_scan(function(cb)
        scanner.scan_for_kits(empty_out, cb)
      end)
      assert.is_true(r_empty:is_ok(), r_empty.message)
      assert.same({ "[]" }, vim.fn.readfile(empty_out))

      -- Hand-written kit with same name as a scanned kit is preserved without duplicate names.
      local bin2 = vim.fs.joinpath(dir, "bin2")
      local gcc_c = make_fake_compiler(bin2, "gcc", "gcc (GCC) 14.1.0")
      vim.env.PATH = bin2

      local conflict_out = vim.fs.joinpath(dir, "conflict-kits.json")
      vim.fn.writefile({
        vim.json.encode({
          {
            name = "GCC 14.1.0",
            toolchainFile = "/custom/toolchain.cmake",
          },
        }),
      }, conflict_out)

      local r_conflict = wait_scan(function(cb)
        scanner.scan_for_kits(conflict_out, cb)
      end)
      assert.is_true(r_conflict:is_ok(), r_conflict.message)
      local merged = read_kits(conflict_out)
      assert.equals(2, #merged)
      assert.equals("GCC 14.1.0", merged[1].name)
      assert.equals("/custom/toolchain.cmake", merged[1].toolchainFile)
      assert.equals("GCC 14.1.0 (" .. gcc_c .. ")", merged[2].name)
      assert.equals(gcc_c, vim.fs.normalize(merged[2].compilers.C))
    end
  )

  it("invokes scanner through the CMakeScanForKits user command", function()
    local cmake = require("cmake-tools")
    local bin = vim.fs.joinpath(dir, "cmd_bin")
    make_fake_compiler(bin, "gcc", "gcc (GCC) 13.4.0")
    vim.env.PATH = bin

    local out_path = vim.fs.joinpath(dir, "cmd-kits.json")
    cmake.setup({
      cmake_kits_path = out_path,
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
    })

    vim.cmd("runtime plugin/cmake-tools.lua")
    vim.cmd("CMakeScanForKits")

    assert.is_true(vim.wait(10000, function()
      return vim.fn.filereadable(out_path) == 1
    end, 20))
    local written = read_kits(out_path)
    assert.equals(1, #written)
    assert.equals("GCC 13.4.0", written[1].name)
  end)
end)
