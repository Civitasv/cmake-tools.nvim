describe("QuickStart C++ library contract", function()
  it("generates a library project that CMake can configure and build", function()
    local root = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    require("cmake-tools").setup({ cmake_regenerate_on_save = false })
    local input, select = vim.ui.input, vim.ui.select
    vim.ui.input = function(_, choose)
      choose("fixture")
    end
    vim.ui.select = function(items, opts, choose)
      local wanted = opts.prompt == "Select project type" and "library" or "Cpp"
      for index, item in ipairs(items) do
        if item == wanted then
          return choose(item, index)
        end
      end
      error("Missing QuickStart choice")
    end
    require("cmake-tools.quickstart").quick_start({})
    local generated = vim.wait(5000, function()
      return vim.fn.filereadable(dir .. "/fixture.cpp") == 1
    end, 20)
    vim.ui.input, vim.ui.select = input, select
    assert.is_true(generated, "QuickStart did not create its library source")
    local output = vim.fn.system({ "cmake", "-S", dir, "-B", dir .. "/build", "-G", "Ninja" })
    local status = vim.v.shell_error
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
    assert.equals(0, status, "RED: generated C++ library configuration: " .. output)
  end)
end)
