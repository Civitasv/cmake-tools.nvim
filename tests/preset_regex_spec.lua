describe("CMake regex condition contract", function()
  it("does not offer a preset whose matches expression is false", function()
    local Preset = require("cmake-tools.preset")
    local preset = Preset:new(vim.fn.getcwd(), {
      name = "disabled",
      condition = { type = "matches", string = "Linux", regex = "^Windows$" },
    }, function() end)
    assert.is_true(preset.disabled, "RED: nonmatching preset regex")
  end)
end)
