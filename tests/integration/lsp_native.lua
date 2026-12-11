describe("native LSP refresh without nvim-lspconfig", function()
  it("does not require the legacy LspRestart user command", function()
    local root = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/build", "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({ "int main(void) { return 0; }" }, dir .. "/main.c")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))
    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_build_directory = dir .. "/build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "lsp" },
    })
    cmake.clangd_on_new_config({ cmd = { "clangd" } })
    local id = vim.lsp.start({
      name = "clangd",
      cmd = { "python3", root .. "/tests/fixtures/lsp_server.py" },
      root_dir = dir,
    })
    assert.is_not_nil(id)
    assert.is_true(vim.wait(10000, function()
      local client = vim.lsp.get_client_by_id(id)
      return client and client.initialized
    end, 20))
    assert.equals(0, vim.fn.exists(":LspRestart"))
    local ok, err = pcall(cmake.configure_compile_commands)
    assert.is_true(ok, err)
    local new_id
    assert.is_true(vim.wait(10000, function()
      for _, client in ipairs(vim.lsp.get_clients({ name = "clangd", bufnr = 0 })) do
        if client.id ~= id and client.initialized then
          new_id = client.id
          return true
        end
      end
      return false
    end, 20))
    vim.lsp.stop_client(new_id, true)
    vim.cmd("enew!")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)
end)
