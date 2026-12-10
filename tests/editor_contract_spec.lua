describe("editor integration behavior", function()
  it("shows target hints and removes old virtual text", function()
    local hints = require("cmake-tools.hints")
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "int main() {}" })
    hints.show(buf, { { type = "executable", name = "app" } })
    local marks = vim.api.nvim_buf_get_extmarks(buf, hints.ns_id, 0, -1, { details = true })
    assert.equals(1, #marks)
    assert.equals("executable(app)", marks[1][4].virt_text[1][1])
    hints.show(buf, {})
    assert.same({}, vim.api.nvim_buf_get_extmarks(buf, hints.ns_id, 0, -1, {}))
  end)
end)

describe("QuickStart executable templates", function()
  local root = vim.fn.getcwd()
  local dir
  local input
  local select

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    input = vim.ui.input
    select = vim.ui.select
  end)

  after_each(function()
    vim.ui.input = input
    vim.ui.select = select
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("generates a C project from interactive choices", function()
    require("cmake-tools").setup({ cmake_regenerate_on_save = false })
    vim.ui.input = function(_, choose)
      choose("fixture")
    end
    vim.ui.select = function(items, opts, choose)
      local expected = opts.prompt == "Select project type" and "executable" or "C"
      for index, item in ipairs(items) do
        if item == expected then
          return choose(item, index)
        end
      end
      error("QuickStart choice missing: " .. expected)
    end
    require("cmake-tools.quickstart").quick_start({})
    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/main.c") == 1
    end, 20))
    local content = table.concat(vim.fn.readfile(dir .. "/CMakeLists.txt"), "\n")
    assert.is_truthy(content:find('set(PROJECT_NAME "fixture")', 1, true))
    assert.is_truthy(content:find("main.c", 1, true))
  end)
end)
