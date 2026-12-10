describe("documented minimum Neovim version", function()
  it("loads and initializes the plugin without compatibility shims", function()
    local cmake = require("cmake-tools")
    cmake.setup({ cmake_regenerate_on_save = false, cmake_virtual_text_support = false })
    assert.is_function(cmake.generate)
  end)

end)
