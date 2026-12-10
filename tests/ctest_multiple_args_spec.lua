describe("CTest command argument boundaries", function()
  it("passes multiple command options as separate process arguments", function()
    local ctest = require("cmake-tools.test.ctest")
    local utils = require("cmake-tools.utils")
    local before = utils.run
    local observed
    utils.run = function(_, _, _, args)
      observed = args
    end
    local config = { cwd = vim.fn.getcwd(), env_script = "", runner = { name = "quickfix" } }
    ctest.run("ctest", {}, config, {
      preset = "dev",
      args = "--output-on-failure --stop-on-failure",
      fargs = { "--output-on-failure", "--stop-on-failure" },
    })
    utils.run = before
    assert.same(
      { "--preset", "dev", "--output-on-failure", "--stop-on-failure" },
      observed,
      "RED: CTest multiple argument boundaries"
    )
  end)
end)
