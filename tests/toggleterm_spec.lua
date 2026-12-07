describe("toggleterm executor", function()
  local toggleterm
  local term

  before_each(function()
    package.loaded["cmake-tools.toggleterm"] = nil
    package.loaded["toggleterm"] = {}
    package.loaded["toggleterm.terminal"] = {
      Terminal = {
        new = function(_, opts)
          term = {
            job_id = 1,
            opts = opts,
            open = function() end,
            is_open = function()
              return true
            end,
          }
          return term
        end,
      },
    }
    toggleterm = require("cmake-tools.toggleterm")
  end)

  after_each(function()
    package.loaded["cmake-tools.toggleterm"] = nil
    package.loaded["toggleterm"] = nil
    package.loaded["toggleterm.terminal"] = nil
  end)

  it("has no active job when on_exit runs", function()
    local active
    toggleterm.run("cmake", "", {}, {}, vim.loop.cwd(), {}, function()
      active = toggleterm.has_active_job()
    end)
    term.opts.on_exit(term, 1, 0)
    assert.is_false(active)
  end)
end)
