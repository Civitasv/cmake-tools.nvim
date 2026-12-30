describe("editor integration behavior", function()
  it("shows target hints and removes old virtual text", function()
    local hints = require("cmake-tools.hints")
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "int main() {}" })
    hints.show(buf, { { type = "executable", name = "app" } })
    local marks = vim.api.nvim_buf_get_extmarks(buf, hints.ns_id, 0, -1, { details = true })
    assert.equals(1, #marks)
    assert.equals("executable(app)", marks[1][4].virt_text[1][1])
    hints.show(buf, {})
    assert.same({}, vim.api.nvim_buf_get_extmarks(buf, hints.ns_id, 0, -1, {}))
  end)
end)

describe("QuickStart executable templates", function()
  local root = vim.fn.getcwd()
  local dir
  local input
  local select

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    input = vim.ui.input
    select = vim.ui.select
  end)

  after_each(function()
    vim.ui.input = input
    vim.ui.select = select
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  for _, switch in ipairs({ true, false }) do
    it(
      switch and "cancels a delayed QuickStart after cd"
        or "preserves a preexisting source without creating CMakeLists",
      function()
        require("cmake-tools").setup({ cmake_regenerate_on_save = false })
        local done = false
        vim.ui.input = function(_, choose)
          choose("fixture")
        end
        vim.ui.select = function(items, opts, choose)
          local project = opts.prompt == "Select project type"
          local wanted = project and "executable" or "C"
          if not project then
            if switch then
              vim.fn.mkdir("other")
              vim.cmd.cd("other")
              vim.fn.writefile({ "original" }, "CMakeLists.txt")
            end
            vim.fn.writefile({ "source" }, "main.c")
          end
          choose(wanted, vim.fn.index(items, wanted) + 1)
          if not project then
            vim.schedule(function()
              done = true
            end)
          end
        end
        require("cmake-tools.quickstart").quick_start({})
        assert.is_true(vim.wait(2000, function()
          return done
        end))
        assert.same({ "source" }, vim.fn.readfile("main.c"))
        if switch then
          assert.same({ "original" }, vim.fn.readfile("CMakeLists.txt"))
        end
        assert.equals(0, vim.fn.filereadable(dir .. "/CMakeLists.txt"))
      end
    )
  end

  it("generates a C project from interactive choices", function()
    require("cmake-tools").setup({ cmake_regenerate_on_save = false })
    vim.ui.input = function(_, choose)
      choose("fixture")
    end
    vim.ui.select = function(items, opts, choose)
      local expected = opts.prompt == "Select project type" and "executable" or "C"
      for index, item in ipairs(items) do
        if item == expected then
          return choose(item, index)
        end
      end
      error("QuickStart choice missing: " .. expected)
    end
    require("cmake-tools.quickstart").quick_start({})
    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/main.c") == 1
    end, 20))
    local content = table.concat(vim.fn.readfile(dir .. "/CMakeLists.txt"), "\n")
    assert.is_truthy(content:find('set(PROJECT_NAME "fixture")', 1, true))
    assert.is_truthy(content:find("main.c", 1, true))
  end)

  it("generates a C++ executable project that configures and builds", function()
    require("cmake-tools").setup({ cmake_regenerate_on_save = false })
    vim.ui.input = function(_, choose)
      choose("fixture")
    end
    vim.ui.select = function(items, opts, choose)
      local wanted = opts.prompt == "Select project type" and "executable" or "Cpp"
      for index, item in ipairs(items) do
        if item == wanted then
          return choose(item, index)
        end
      end
      error("QuickStart choice missing: " .. wanted)
    end
    require("cmake-tools.quickstart").quick_start({})
    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/main.cpp") == 1
    end, 20))
    local output = vim.fn.system({ "cmake", "-S", dir, "-B", dir .. "/build", "-G", "Ninja" })
    assert.equals(0, vim.v.shell_error, output)
    output = vim.fn.system({ "cmake", "--build", dir .. "/build" })
    assert.equals(0, vim.v.shell_error, output)
    local binary = vim.fn.has("win32") == 1 and "fixture.exe" or "fixture"
    assert.equals(1, vim.fn.filereadable(dir .. "/build/" .. binary))
  end)

  it("does not overwrite an existing CMake project", function()
    local existing = { "cmake_minimum_required(VERSION 3.15)" }
    vim.fn.writefile(existing, dir .. "/CMakeLists.txt")
    require("cmake-tools").setup({ cmake_regenerate_on_save = false })
    vim.ui.input = function()
      error("QuickStart must not prompt for an existing project")
    end
    require("cmake-tools.quickstart").quick_start({})
    assert.same(existing, vim.fn.readfile(dir .. "/CMakeLists.txt"))
  end)

  it("does not create files when the project type picker is cancelled", function()
    require("cmake-tools").setup({ cmake_regenerate_on_save = false })
    local finished = false
    vim.ui.input = function(_, choose)
      choose("fixture")
    end
    vim.ui.select = function(_, _, choose)
      choose(nil, nil)
      vim.schedule(function()
        finished = true
      end)
    end
    require("cmake-tools.quickstart").quick_start({})
    assert.is_true(vim.wait(5000, function()
      return finished
    end, 20))
    assert.same({}, vim.fn.readdir(dir))
  end)
end)

describe("editor autocmd ownership", function()
  it("registers only one virtual target refresh after repeated setup", function()
    local cwd = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    local cmake = require("cmake-tools")
    local opts = { cmake_virtual_text_support = true, cmake_regenerate_on_save = false }
    cmake.setup(opts)
    cmake.setup(opts)
    local count = #vim.api.nvim_get_autocmds({ group = "cmaketools", event = "CursorMoved" })
    vim.cmd("cd " .. vim.fn.fnameescape(cwd))
    vim.fn.delete(dir, "rf")
    assert.equals(1, count)
  end)

  it("indexes target sources by normalized path for source hint lookups", function()
    local const = require("cmake-tools.const")
    local Config = require("cmake-tools.config")
    local Result = require("cmake-tools.result")
    local Types = require("cmake-tools.types")
    local config = Config:new(const)
    local source = config.cwd .. "/src/Main.cpp"
    config.get_codemodel_targets = function()
      return Result:new(Types.SUCCESS, {
        { name = "app", jsonFile = "app.json" },
        { name = "lib", jsonFile = "lib.json" },
      })
    end
    config.get_code_model_target_info = function(_, target)
      return {
        name = target.name,
        type = target.name == "app" and "EXECUTABLE" or "STATIC_LIBRARY",
        paths = { build = "." },
        artifacts = target.name == "app" and { { path = "app" } } or nil,
        sources = { { path = "src/Main.cpp" } },
      }
    end

    assert.same({
      { name = "app", type = "executable" },
      { name = "lib", type = "static library" },
    }, config:targets_for_source(source))
    assert.same({}, config:targets_for_source(config.cwd .. "/other.cpp"))
  end)

  it("keeps functional clangd transports and initializes ccls options", function()
    local cmake = require("cmake-tools")
    cmake.setup({ cmake_regenerate_on_save = false })
    local transport = function() end
    local clangd = { cmd = transport }
    cmake.clangd_on_new_config(clangd)
    assert.equals(transport, clangd.cmd)
    local ccls = {}
    cmake.ccls_on_new_config(ccls)
    assert.equals(
      cmake.get_config():build_directory_path(),
      ccls.init_options.compilationDatabaseDirectory
    )
  end)

  it("clears lsp_type on repeated setup", function()
    local cmake = require("cmake-tools")
    local const = require("cmake-tools.const")
    cmake.setup({ cmake_regenerate_on_save = false, cmake_virtual_text_support = false })
    cmake.clangd_on_new_config({ cmd = { "clangd" } })
    assert.equals("clangd", const.lsp_type)
    cmake.setup({ cmake_regenerate_on_save = false, cmake_virtual_text_support = false })
    assert.is_nil(const.lsp_type)
  end)

  it("auto-detects workspace clangd and ccls clients without legacy hooks", function()
    local root = vim.fn.getcwd()
    local base = vim.fn.tempname()
    local dir = base .. "/project-two"
    local sibling = base .. "/project"
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.mkdir(sibling, "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))

    local cmake = require("cmake-tools")
    local const = require("cmake-tools.const")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })
    assert.is_nil(const.lsp_type)

    local buf = vim.api.nvim_create_buf(false, true)
    local stopped = {}
    local started = {}
    local attached = {}
    local next_id = 100
    local fake_clients = {
      clangd = {
        {
          id = 1,
          name = "clangd",
          config = {
            name = "clangd",
            cmd = { "clangd", "--compile-commands-dir=/stale" },
            root_dir = dir,
          },
          attached_buffers = { [buf] = true },
          stop = function(self)
            table.insert(stopped, self.id)
          end,
        },
        {
          id = 2,
          name = "clangd",
          config = {
            name = "clangd",
            cmd = { "clangd" },
            root_dir = sibling,
          },
          attached_buffers = { [buf] = true },
          stop = function(self)
            table.insert(stopped, self.id)
          end,
        },
      },
      ccls = {
        {
          id = 3,
          name = "ccls",
          config = {
            name = "ccls",
            cmd = { "ccls" },
            root_dir = dir,
          },
          attached_buffers = { [buf] = true },
          stop = function(self)
            table.insert(stopped, self.id)
          end,
        },
      },
    }

    local old_get_clients = vim.lsp.get_clients
    local old_start = vim.lsp.start
    local old_attach = vim.lsp.buf_attach_client
    vim.lsp.get_clients = function(filter)
      return fake_clients[filter and filter.name] or {}
    end
    vim.lsp.start = function(cfg, opts)
      next_id = next_id + 1
      table.insert(started, { id = next_id, config = cfg, opts = opts })
      return next_id
    end
    vim.lsp.buf_attach_client = function(b, id)
      table.insert(attached, { buf = b, id = id })
      return true
    end

    local ok, err = pcall(cmake.configure_compile_commands)

    vim.lsp.get_clients = old_get_clients
    vim.lsp.start = old_start
    vim.lsp.buf_attach_client = old_attach
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(base, "rf")

    assert.is_true(ok, err)
    assert.is_nil(const.lsp_type)
    assert.equals(2, #started)
    local expected_build = vim.fs.normalize(dir .. "/build")
    assert.equals("clangd", started[1].config.name)
    assert.same(
      { "clangd", "--compile-commands-dir=" .. expected_build },
      { started[1].config.cmd[1], (started[1].config.cmd[2]:gsub("\\", "/")) }
    )
    assert.equals("ccls", started[2].config.name)
    assert.equals(
      expected_build,
      vim.fs.normalize(started[2].config.init_options.compilationDatabaseDirectory)
    )
    assert.same({ 1, 3 }, stopped)
  end)

  it("refreshes functional cmd and detached clients without invoking :lsp restart", function()
    local root = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))

    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })

    local transport = function() end
    cmake.clangd_on_new_config({ cmd = transport })

    local lsp_cmd_calls = {}
    local old_cmd = vim.cmd
    vim.cmd = function(cmd)
      if type(cmd) == "string" and cmd:match("^lsp%s") then
        table.insert(lsp_cmd_calls, cmd)
        return
      end
      return old_cmd(cmd)
    end

    local stopped = {}
    local started = {}
    local old_get_clients = vim.lsp.get_clients
    local old_start = vim.lsp.start
    vim.lsp.get_clients = function(filter)
      if filter and filter.name == "clangd" then
        return {
          {
            id = 7,
            name = "clangd",
            config = { name = "clangd", cmd = transport, root_dir = dir },
            attached_buffers = {},
            stop = function(self)
              table.insert(stopped, self.id)
            end,
          },
        }
      end
      return {}
    end
    vim.lsp.start = function(cfg, opts)
      table.insert(started, { config = cfg, opts = opts })
      return 8
    end

    local ok, err = pcall(cmake.configure_compile_commands)

    vim.lsp.get_clients = old_get_clients
    vim.lsp.start = old_start
    vim.cmd = old_cmd
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")

    assert.is_true(ok, err)
    assert.same({}, lsp_cmd_calls)
    assert.equals(1, #started)
    assert.equals(transport, started[1].config.cmd)
    assert.is_false(started[1].opts.attach)
    assert.same({ 7 }, stopped)
  end)

  it("ignores lsp config hooks when called without an active project context", function()
    local Editor = require("cmake-tools.editor")
    local clangd = { cmd = { "clangd" } }
    local ccls = {}
    Editor.clangd_on_new_config(nil, clangd)
    Editor.ccls_on_new_config(nil, ccls)
    assert.same({ "clangd" }, clangd.cmd)
    assert.is_nil(ccls.init_options)
  end)
end)
