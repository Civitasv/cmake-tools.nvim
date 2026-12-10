describe("process and filesystem regressions", function()
  local dir

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    require("cmake-tools.notification").setup({
      runner = { enabled = false },
      executor = { enabled = false },
    })
  end)

  after_each(function()
    vim.cmd("enew!")
    vim.fn.delete(dir, "rf")
  end)

  it("saves named modified buffers without attempting to write an unnamed buffer", function()
    local utils = require("cmake-tools.utils")
    local filename = dir .. "/source.c"
    vim.cmd("edit " .. vim.fn.fnameescape(filename))
    local named = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(named, 0, -1, false, { "named source" })
    vim.cmd("hide enew")
    local unnamed = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(unnamed, 0, -1, false, { "unsaved notes" })
    utils.save_all_named_buffers()
    assert.same({ "named source" }, vim.fn.readfile(filename))
    assert.is_true(vim.bo[unnamed].modified)
    assert.same({ "unsaved notes" }, vim.api.nvim_buf_get_lines(unnamed, 0, -1, false))
  end)

  it("links a compilation database with spaces and leaves an identical link intact", function()
    local utils = require("cmake-tools.utils")
    local source = dir .. "/build with spaces/compile_commands.json"
    local target = dir .. "/project with spaces/compile_commands.json"
    vim.fn.mkdir(vim.fn.fnamemodify(source, ":h"), "p")
    vim.fn.writefile({ "[]" }, source)
    utils.softlink(source, target)
    assert.equals(vim.fs.normalize(source), vim.fs.normalize(vim.loop.fs_readlink(target)))
    assert.same({ "[]" }, vim.fn.readfile(target))
    utils.softlink(source, target)
    assert.equals(vim.fs.normalize(source), vim.fs.normalize(vim.loop.fs_readlink(target)))
  end)

  it("returns a non-success result for a failed real command and logs output", function()
    local utils = require("cmake-tools.utils")
    local Types = require("cmake-tools.types")
    local opts = {
      name = "quickfix",
      opts = { show = "only_on_error", position = "belowright", size = 10, encoding = "utf-8" },
    }
    local result
    local count = 0
    utils.execute("cmake", "", {}, { "-E", "false" }, dir, opts, function(value)
      result = value
      count = count + 1
    end)
    assert.is_true(vim.wait(10000, function()
      return result ~= nil
    end, 20))
    assert.equals(Types.CMAKE_RUN_FAILED, result.code)
    assert.equals(1, count)
    assert.is_truthy(result.message:find("exited with code", 1, true))
    local qf = vim.fn.getqflist()
    assert.is_true(vim.tbl_contains(
      vim.tbl_map(function(item)
        return item.text
      end, qf),
      "Exited with code 1"
    ))
    assert.is_false(require("cmake-tools.quickfix").has_active_job(opts.opts))
    utils.close_executor(opts)
  end)

  it(
    "passes runner environment, working directory and individual arguments to a real process",
    function()
      local utils = require("cmake-tools.utils")
      local script = dir .. "/inspect.cmake"
      vim.fn.writefile({
        'file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/observed.txt" "$ENV{MODE}|${CMAKE_ARGV3}|${CMAKE_ARGV4}")',
      }, script)
      local result
      local opts = {
        name = "quickfix",
        opts = { show = "only_on_error", position = "belowright", size = 10, encoding = "utf-8" },
      }
      utils.run(
        "cmake",
        "",
        { MODE = "dev" },
        { "-P", script, "two words", "second" },
        dir,
        opts,
        function(value)
          result = value
        end
      )
      assert.is_true(vim.wait(10000, function()
        return result ~= nil
      end, 20))
      assert.is_true(result:is_ok(), result.message)
      assert.same({ "dev|two words|second" }, vim.fn.readfile(dir .. "/observed.txt"))
    end
  )

  it("creates a single scratch buffer and appends execution log lines", function()
    local scratch = require("cmake-tools.scratch")
    scratch.create("quickfix", "terminal")
    local buffer = scratch.buffer
    scratch.create("quickfix", "terminal")
    assert.equals(buffer, scratch.buffer)
    scratch.append("[EXECUTE]: cmake")
    assert.is_true(vim.wait(5000, function()
      return vim.tbl_contains(vim.api.nvim_buf_get_lines(buffer, 0, -1, false), "[EXECUTE]: cmake")
    end, 20))
    vim.api.nvim_buf_delete(buffer, { force = true })
    scratch.buffer = nil
  end)

  it("ignores append after scratch buffer deletion and recreates on demand", function()
    local scratch = require("cmake-tools.scratch")
    scratch.create("quickfix", "terminal")
    local first = scratch.buffer
    vim.api.nvim_buf_delete(first, { force = true })
    scratch.append("[EXECUTE]: after delete")
    local drained = false
    vim.schedule(function()
      drained = true
    end)
    assert.is_true(vim.wait(5000, function()
      return drained
    end, 20))
    scratch.create("quickfix", "terminal")
    assert.is_true(vim.api.nvim_buf_is_valid(scratch.buffer))
    assert.not_equals(first, scratch.buffer)
    vim.api.nvim_buf_delete(scratch.buffer, { force = true })
    scratch.buffer = nil
  end)
end)
