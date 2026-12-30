describe("settings window", function()
  local window = require("cmake-tools.window")

  after_each(function()
    if window.is_open() then
      window.close_menu()
    end
    window.on_save = nil
  end)

  it("saves explicit writes and the final edit before closing", function()
    local saved = {}
    window.on_save = function(content)
      table.insert(saved, content)
    end
    window.set_content("return {}")
    window.open()

    vim.api.nvim_buf_set_lines(window.bufh, 0, -1, false, { "return { value = 1 }" })
    vim.cmd("write")
    assert.equals("return { value = 1 }\n", saved[#saved])
    assert.is_false(vim.bo[window.bufh].modified)

    vim.api.nvim_buf_set_lines(window.bufh, 0, -1, false, { "return { value = 2 }" })
    window.close_menu()
    assert.equals("return { value = 2 }\n", saved[#saved])
  end)
end)
