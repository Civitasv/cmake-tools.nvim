describe("real File API model benchmark", function()
  it("measures cold target mapping and reuses it across warm queries", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local config = require("cmake-tools.config"):new(require("cmake-tools.const"))
    config.cwd = dir
    config:update_build_dir(dir .. "/build")
    local count = 200
    local lines = { "cmake_minimum_required(VERSION 3.15)", "project(benchmark NONE)" }
    for i = 1, count do
      table.insert(lines, "add_custom_target(target_" .. i .. ")")
    end
    vim.fn.writefile(lines, dir .. "/CMakeLists.txt")
    local ok, err = pcall(function()
      assert.is_true(config:generate_build_directory():is_ok())
      local output = vim.fn.system({ "cmake", "-S", dir, "-B", dir .. "/build", "-G", "Ninja" })
      assert.equals(0, vim.v.shell_error, output)
      local read = config.get_code_model_target_info
      local reads = 0
      config.get_code_model_target_info = function(self, target)
        reads = reads + 1
        return read(self, target)
      end
      local start = vim.loop.hrtime()
      local result = config:build_targets_with_sources()
      local cold = (vim.loop.hrtime() - start) / 1e6
      assert.is_true(result:is_ok(), result.message)
      assert.equals(count, #result.data.targets)
      assert.equals(count, reads)
      start = vim.loop.hrtime()
      for _ = 1, 100 do
        assert.is_true(config:build_targets_with_sources():is_ok())
      end
      local warm = (vim.loop.hrtime() - start) / 1e6
      assert.equals(count, reads, "warm queries must not re-read target JSON")
      print(
        string.format(
          "MODEL_BENCH targets=%d cold_ms=%.3f warm_100_ms=%.3f reads=%d",
          count,
          cold,
          warm,
          reads
        )
      )
    end)
    vim.fn.delete(dir, "rf")
    assert.is_true(ok, err)
  end)
end)
