describe("CTest execution argument contract", function()
  it("forwards preset, test selection, environment and an extra argument", function()
    local ctest = require("cmake-tools.test.ctest")
    local utils = require("cmake-tools.utils")
    local run = utils.run
    local observed
    utils.run = function(cmd, script, env, args, cwd, runner)
      observed = { cmd, script, env, args, cwd, runner }
    end
    local runner = { name = "quickfix", opts = {} }
    local config = { env_script = "", cwd = vim.fn.getcwd(), runner = runner }
    local ok, err = pcall(function()
      ctest.run("ctest", { MODE = "test" }, config, {
        preset = "dev",
        test_name = "app",
        args = "--output-on-failure",
      })
      assert.same({
        "ctest",
        "",
        { MODE = "test" },
        { "--preset", "dev", "-R", "app", "--output-on-failure" },
        config.cwd,
        runner,
      }, observed)
    end)
    utils.run = run
    assert.is_true(ok, err)
  end)
end)
