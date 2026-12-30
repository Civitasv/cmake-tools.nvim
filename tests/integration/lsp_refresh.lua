describe("LSP compile database refresh integration", function()
  for _, layout in ipairs({ "same", "parent", "sibling" }) do
    it("checks a real legacy LSP client with " .. layout .. " workspace root", function()
      local root = vim.fn.getcwd()
      local base = vim.fn.tempname()
      local dir = base .. "/project-two"
      vim.fn.mkdir(base .. "/project", "p")
      vim.fn.mkdir(dir .. "/build", "p")
      vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
      vim.fn.writefile({ "int main(void) { return 0; }" }, dir .. "/main.c")
      vim.cmd("cd " .. vim.fn.fnameescape(dir))
      vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))
      local buf = vim.api.nvim_get_current_buf()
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
        root_dir = layout == "same" and dir
          or layout == "parent" and vim.fs.dirname(dir)
          or base .. "/project",
      })
      assert.is_not_nil(id)
      assert.is_true(vim.wait(10000, function()
        local client = vim.lsp.get_client_by_id(id)
        return client and client.initialized
      end, 20))
      local calls = {}
      vim.api.nvim_create_user_command("LspRestart", function(args)
        table.insert(calls, tonumber(args.args))
      end, { nargs = 1 })
      local ok, err = pcall(cmake.configure_compile_commands)
      vim.api.nvim_del_user_command("LspRestart")
      vim.lsp.stop_client(id, true)
      assert.is_true(ok, err)
      assert.same(layout == "sibling" and {} or { id }, calls)
      assert.equals(buf, vim.api.nvim_get_current_buf())
      vim.cmd("enew!")
      vim.cmd("cd " .. vim.fn.fnameescape(root))
      vim.fn.delete(base, "rf")
    end)
  end
end)
