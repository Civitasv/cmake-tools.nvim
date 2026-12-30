describe("native LSP refresh without nvim-lspconfig", function()
  local root = vim.fn.getcwd()
  local temp_paths = {}

  local function stop_all_clients()
    for _, client in ipairs(vim.lsp.get_clients()) do
      if type(client.stop) == "function" then
        client:stop(true)
      else
        vim.lsp.stop_client(client.id, true)
      end
    end
    vim.wait(2000, function()
      return #vim.lsp.get_clients() == 0
    end, 20)
  end

  local function wait_client_ready(id)
    assert.is_true(vim.wait(10000, function()
      local client = vim.lsp.get_client_by_id(id)
      return client and client.initialized
    end, 20))
  end

  before_each(function()
    temp_paths = {}
  end)

  after_each(function()
    if vim.lsp.enable then
      pcall(vim.lsp.enable, "clangd", false)
    end
    stop_all_clients()
    vim.cmd("enew!")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    for _, path in ipairs(temp_paths) do
      vim.fn.delete(path, "rf")
    end
  end)

  it("does not require the legacy LspRestart user command", function()
    local dir = vim.fn.tempname()
    table.insert(temp_paths, dir)
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({ "int main(void) { return 0; }" }, dir .. "/main.c")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))
    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })
    cmake.clangd_on_new_config({ cmd = { "clangd" } })
    local id = vim.lsp.start({
      name = "clangd",
      cmd = { "python3", root .. "/tests/fixtures/lsp_server.py" },
      root_dir = dir,
    })
    assert.is_not_nil(id)
    wait_client_ready(id)
    assert.equals(0, vim.fn.exists(":LspRestart"))
    local ok, err = pcall(cmake.configure_compile_commands)
    assert.is_true(ok, err)
    local new_client
    assert.is_true(vim.wait(10000, function()
      for _, client in ipairs(vim.lsp.get_clients({ name = "clangd", bufnr = 0 })) do
        if client.id ~= id and client.initialized then
          new_client = client
          return true
        end
      end
      return false
    end, 20))
    assert.equals(
      "--compile-commands-dir=" .. cmake.get_config():build_directory_path(),
      new_client.config.cmd[#new_client.config.cmd]
    )
  end)

  it("auto-detects clangd without legacy hooks and skips sibling workspaces", function()
    local base = vim.fn.tempname()
    table.insert(temp_paths, base)
    local dir = base .. "/project-two"
    local sibling = base .. "/project"
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.mkdir(sibling, "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({ "int main(void) { return 0; }" }, dir .. "/main.c")
    vim.fn.writefile({ "int other(void) { return 1; }" }, sibling .. "/other.c")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    vim.cmd("edit " .. vim.fn.fnameescape(sibling .. "/other.c"))
    local sibling_buf = vim.api.nvim_get_current_buf()
    local sibling_id = vim.lsp.start({
      name = "clangd",
      cmd = { "python3", root .. "/tests/fixtures/lsp_server.py" },
      root_dir = sibling,
    })
    assert.is_not_nil(sibling_id)
    wait_client_ready(sibling_id)

    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))
    local main_buf = vim.api.nvim_get_current_buf()
    local main_id = vim.lsp.start({
      name = "clangd",
      cmd = {
        "python3",
        root .. "/tests/fixtures/lsp_server.py",
        "--compile-commands-dir=/stale",
      },
      root_dir = dir,
    })
    assert.is_not_nil(main_id)
    wait_client_ready(main_id)

    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })
    assert.is_nil(require("cmake-tools.const").lsp_type)

    local ok, err = pcall(cmake.configure_compile_commands)
    assert.is_true(ok, err)

    local new_client
    assert.is_true(vim.wait(10000, function()
      for _, client in ipairs(vim.lsp.get_clients({ name = "clangd", bufnr = main_buf })) do
        if client.id ~= main_id and client.initialized then
          new_client = client
          return true
        end
      end
      return false
    end, 20))
    assert.same({
      "python3",
      root .. "/tests/fixtures/lsp_server.py",
      "--compile-commands-dir=" .. cmake.get_config():build_directory_path(),
    }, new_client.config.cmd)

    local sibling_clients = vim.lsp.get_clients({ name = "clangd", bufnr = sibling_buf })
    assert.equals(1, #sibling_clients)
    assert.equals(sibling_id, sibling_clients[1].id)
    assert.same(
      { "python3", root .. "/tests/fixtures/lsp_server.py" },
      sibling_clients[1].config.cmd
    )
  end)

  it("auto-detects ccls without legacy hooks and updates init_options", function()
    local dir = vim.fn.tempname()
    table.insert(temp_paths, dir)
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({ "int main(void) { return 0; }" }, dir .. "/main.c")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))
    local id = vim.lsp.start({
      name = "ccls",
      cmd = { "python3", root .. "/tests/fixtures/lsp_server.py" },
      root_dir = dir,
    })
    assert.is_not_nil(id)
    wait_client_ready(id)

    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })
    assert.is_nil(require("cmake-tools.const").lsp_type)

    local ok, err = pcall(cmake.configure_compile_commands)
    assert.is_true(ok, err)

    local new_client
    assert.is_true(vim.wait(10000, function()
      for _, client in ipairs(vim.lsp.get_clients({ name = "ccls", bufnr = 0 })) do
        if client.id ~= id and client.initialized then
          new_client = client
          return true
        end
      end
      return false
    end, 20))
    assert.equals(
      cmake.get_config():build_directory_path(),
      new_client.config.init_options.compilationDatabaseDirectory
    )
  end)

  it("refreshes a functional cmd client with the updated build directory", function()
    local dir = vim.fn.tempname()
    table.insert(temp_paths, dir)
    vim.fn.mkdir(dir .. "/build-debug", "p")
    vim.fn.mkdir(dir .. "/build-release", "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({ "int main(void) { return 0; }" }, dir .. "/main.c")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))

    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build-debug",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })

    local spawned_cmds = {}
    local base_cmd = { "python3", root .. "/tests/fixtures/lsp_server.py" }
    local id = vim.lsp.start({
      name = "clangd",
      cmd = function(dispatchers)
        local cmd = vim.deepcopy(base_cmd)
        cmake.clangd_on_new_config({ cmd = cmd })
        table.insert(spawned_cmds, vim.deepcopy(cmd))
        return vim.lsp.rpc.start(cmd, dispatchers)
      end,
      root_dir = dir,
    })
    assert.is_not_nil(id)
    wait_client_ready(id)
    assert.equals(1, #spawned_cmds)
    assert.equals(
      "--compile-commands-dir=" .. cmake.get_config():build_directory_path(),
      spawned_cmds[1][#spawned_cmds[1]]
    )

    cmake.get_config():update_build_dir(dir .. "/build-release")
    local ok, err = pcall(cmake.configure_compile_commands)
    assert.is_true(ok, err)

    local new_client
    assert.is_true(vim.wait(10000, function()
      for _, client in ipairs(vim.lsp.get_clients({ name = "clangd", bufnr = 0 })) do
        if client.id ~= id and client.initialized then
          new_client = client
          return true
        end
      end
      return false
    end, 20))
    assert.equals(2, #spawned_cmds)
    assert.equals(
      "--compile-commands-dir=" .. cmake.get_config():build_directory_path(),
      spawned_cmds[2][#spawned_cmds[2]]
    )
  end)

  it("restarts a detached client without attaching it to an unrelated buffer", function()
    local dir = vim.fn.tempname()
    table.insert(temp_paths, dir)
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/CMakeLists.txt"))
    local cmake_buf = vim.api.nvim_get_current_buf()

    local id = vim.lsp.start({
      name = "clangd",
      cmd = { "python3", root .. "/tests/fixtures/lsp_server.py" },
      root_dir = dir,
    }, { attach = false })
    assert.is_not_nil(id)
    wait_client_ready(id)

    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })

    local ok, err = pcall(cmake.configure_compile_commands)
    assert.is_true(ok, err)

    local new_client
    assert.is_true(vim.wait(10000, function()
      for _, client in ipairs(vim.lsp.get_clients({ name = "clangd" })) do
        if client.id ~= id and client.initialized then
          new_client = client
          return true
        end
      end
      return false
    end, 20))
    assert.equals(
      "--compile-commands-dir=" .. cmake.get_config():build_directory_path(),
      new_client.config.cmd[#new_client.config.cmd]
    )
    assert.same({}, vim.lsp.get_clients({ name = "clangd", bufnr = cmake_buf }))
  end)

  it("refreshes a client started via vim.lsp.config and vim.lsp.enable", function()
    if not vim.lsp.config or not vim.lsp.enable then
      return
    end
    local dir = vim.fn.tempname()
    table.insert(temp_paths, dir)
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({ "int main(void) { return 0; }" }, dir .. "/main.c")
    vim.cmd("filetype on")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))

    vim.lsp.config("clangd", {
      cmd = { "python3", root .. "/tests/fixtures/lsp_server.py" },
      root_markers = { "CMakeLists.txt" },
      filetypes = { "c" },
    })
    vim.lsp.enable("clangd")
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))

    local initial_client
    assert.is_true(vim.wait(10000, function()
      local clients = vim.lsp.get_clients({ name = "clangd", bufnr = 0 })
      if #clients > 0 and clients[1].initialized then
        initial_client = clients[1]
        return true
      end
      return false
    end, 20))

    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })
    local ok, err = pcall(cmake.configure_compile_commands)
    assert.is_true(ok, err)

    local new_client
    assert.is_true(vim.wait(10000, function()
      for _, client in ipairs(vim.lsp.get_clients({ name = "clangd", bufnr = 0 })) do
        if client.id ~= initial_client.id and client.initialized then
          new_client = client
          return true
        end
      end
      return false
    end, 20))
    assert.equals(
      "--compile-commands-dir=" .. cmake.get_config():build_directory_path(),
      new_client.config.cmd[#new_client.config.cmd]
    )
  end)
end)
