describe("CMake regex condition contract", function()
  it("does not offer a preset whose matches expression is false", function()
    local Preset = require("cmake-tools.preset")
    local preset = Preset:new(vim.fn.getcwd(), {
      name = "disabled",
      condition = { type = "matches", string = "Linux", regex = "^Windows$" },
    }, function() end)
    assert.is_true(preset.disabled, "RED: nonmatching preset regex")
  end)

  it("matches punctuation literally and handles groups and negation", function()
    local Preset = require("cmake-tools.preset")
    for _, s in ipairs({
      "MODE=Debug",
      "foo@bar",
      "dev~1",
      "x{2}",
      "v1%foo",
      "a&b",
      "x86_64-linux-gnu",
    }) do
      local function disabled(kind)
        return Preset:new(
          vim.fn.getcwd(),
          { name = "dev", condition = { type = kind, string = s, regex = "^(" .. s .. "|other)$" } },
          function() end
        ).disabled
      end
      assert.is_false(disabled("matches"), s)
      assert.is_true(disabled("notMatches"), s)
    end
  end)
end)
