describe("malformed File API recovery", function()
  it("returns a failed result rather than throwing for an incomplete reply", function()
    local dir = vim.fn.tempname()
    local config = require("cmake-tools.config"):new(require("cmake-tools.const"))
    config:update_build_dir(dir)
    vim.fn.mkdir(config.reply_directory.filename, "p")
    vim.fn.writefile(
      { '{"configurations":' },
      config.reply_directory.filename .. "/codemodel-v2-bad.json"
    )
    local ok, result = pcall(function()
      return config:get_codemodel_targets()
    end)
    vim.fn.delete(dir, "rf")
    assert.is_true(ok, "RED: malformed File API must not throw")
    assert.is_false(result:is_ok())
  end)
end)
