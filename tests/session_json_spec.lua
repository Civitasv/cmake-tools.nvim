describe("versioned data-only sessions", function()
  local session
  local config
  local cwd
  local path

  before_each(function()
    session = require("cmake-tools.session")
    local const = require("cmake-tools.const")
    session.setup(const)
    config = require("cmake-tools.config"):new(const)
    cwd = vim.fn.tempname()
    local key = cwd
    if vim.fn.has("win32") == 1 then
      key = key:gsub("/", "\\"):lower()
    end
    path = vim.fn.stdpath("data") .. "/cmake_tools_nvim/" .. vim.fn.sha256(key) .. ".json"
  end)

  after_each(function()
    vim.fn.delete(path)
    vim.fn.delete((path:gsub("%.json$", ".lua")))
  end)

  it("writes versioned JSON and preserves selected target and options", function()
    config.launch_target = "app"
    config.base_settings.generate_options = { "-DTEST=1" }
    config.target_settings = { app = { args = { "two words" }, env = { MODE = "dev" } } }
    session.save(cwd, config)
    assert.equals(1, vim.fn.filereadable(path))
    local document = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
    assert.equals(1, document.version)
    assert.equals("app", document.config.launch_target)
    assert.same(config.target_settings, session.load(cwd).target_settings)
    assert.same({ "-DTEST=1" }, session.load(cwd).base_settings.generate_options)
  end)

  it("rejects unknown versions instead of interpreting their payload", function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile(
      { vim.json.encode({ version = 99, config = { launch_target = "bad" } }) },
      path
    )
    assert.same({}, session.load(cwd))
  end)

  it("ignores runtime fields and invalid known fields in a session", function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile({
      vim.json.encode({
        version = 1,
        config = {
          launch_target = "app",
          build_type = 123,
          runner = { name = "bad" },
          base_settings = { use_preset = "bad" },
        },
      }),
    }, path)
    local loaded = session.load(cwd)
    assert.equals("app", loaded.launch_target)
    assert.is_nil(loaded.build_type)
    assert.is_nil(loaded.runner)
    assert.is_nil(loaded.base_settings.use_preset)
  end)

  it("retains the last valid session when serializing a new value fails", function()
    config.launch_target = "previous"
    session.save(cwd, config)
    config.launch_target = "next"
    config.target_settings = { app = { args = { function() end } } }
    session.save(cwd, config)
    assert.equals("previous", session.load(cwd).launch_target)
  end)

  it("does not overwrite an existing higher-version session file on save", function()
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    local payload = vim.json.encode({ version = 99, config = { launch_target = "future" } })
    vim.fn.writefile({ payload }, path)
    config.launch_target = "current"
    session.save(cwd, config)
    assert.same({ payload }, vim.fn.readfile(path))
  end)
end)
