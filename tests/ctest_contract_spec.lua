describe("CTest execution argument contract", function()
  it("forwards preset, test selection, environment, extra argument and callback", function()
    local ctest = require("cmake-tools.test.ctest")
    local utils = require("cmake-tools.utils")
    local run = utils.run
    local observed
    local cb = function() end
    utils.run = function(cmd, script, env, args, cwd, runner, callback)
      observed = { cmd, script, env, args, cwd, runner, callback }
    end
    local runner = { name = "quickfix", opts = {} }
    local config = { env_script = "", cwd = vim.fn.getcwd(), runner = runner }
    local ok, err = pcall(function()
      ctest.run("ctest", { MODE = "test" }, config, {
        preset = "dev",
        test_name = "app",
        args = "--output-on-failure",
      }, cb)
      assert.same({
        "ctest",
        "",
        { MODE = "test" },
        { "--preset", "dev", "-R", "app", "--output-on-failure" },
        config.cwd,
        runner,
        cb,
      }, observed)
    end)
    utils.run = run
    assert.is_true(ok, err)
  end)

  it("uses supplied ctest_command and cwd and handles non-JSON output safely", function()
    local ctest = require("cmake-tools.test.ctest")
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local tests
    ctest.list_all_tests(dir, nil, function(items)
      tests = items
    end, "cmake", dir)
    assert.is_true(vim.wait(5000, function()
      return tests ~= nil
    end, 20))
    vim.fn.delete(dir, "rf")
    assert.same({}, tests)
  end)
end)
