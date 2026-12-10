describe("preset condition contract", function()
  it("disables anyOf when every condition is false", function()
    local Preset = require("cmake-tools.preset")
    local preset = Preset:new(vim.fn.getcwd(), {
      name = "disabled",
      condition = {
        type = "anyOf",
        conditions = {
          { type = "const", value = false },
          { type = "equals", lhs = "a", rhs = "b" },
        },
      },
    }, function() end)
    assert.is_true(preset.disabled, "RED: anyOf all false")
  end)
end)
