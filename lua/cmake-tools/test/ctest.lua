local Job = require("plenary.job")
local utils = require("cmake-tools.utils")

local ctest = {
  job = nil,
}

function ctest.list_all_tests(build_dir, preset_name, callback, ctest_command, cwd)
  local args
  if preset_name then
    args = { "--preset", preset_name, "--show-only=json-v1" }
  else
    args = { "--test-dir", build_dir, "--show-only=json-v1" }
  end

  ctest.job = Job:new({
    command = ctest_command or "ctest",
    args = args,
    cwd = cwd,
    on_exit = function(j, _, _)
      vim.schedule(function()
        local json_data = table.concat(j:result(), "")
        local ok, result = pcall(vim.json.decode, json_data)
        if not ok or type(result) ~= "table" or type(result.tests) ~= "table" then
          callback({})
          return
        end

        local tests = {}
        for _, item in ipairs(result.tests) do
          local labels = {}
          if item["properties"] then
            for _, prop in ipairs(item["properties"]) do
              if prop["name"] == "LABELS" then
                labels = prop["value"] or {}
                break
              end
            end
          end
          table.insert(tests, { name = item["name"], labels = labels })
        end
        callback(tests)
      end)
    end,
  })

  ctest.job:start()
end

--- Collect all labels from test objects with counts
--- @param tests { name: string, labels: string[] }[]
--- @return { label: string, count: number }[] sorted list of labels with their test counts
function ctest.get_all_labels(tests)
  local label_counts = {}
  for _, test in ipairs(tests) do
    for _, label in ipairs(test.labels) do
      label_counts[label] = (label_counts[label] or 0) + 1
    end
  end

  local labels = {}
  for label, count in pairs(label_counts) do
    table.insert(labels, { label = label, count = count })
  end
  table.sort(labels, function(a, b)
    return a.label < b.label
  end)
  return labels
end

function ctest.run(ctest_command, env, config, opt, callback)
  opt = opt or {}

  local args = {}
  if opt.preset then
    vim.list_extend(args, { "--preset", opt.preset })
  else
    vim.list_extend(args, { "--test-dir", opt.build_dir })
  end

  if opt.label then
    vim.list_extend(args, { "-L", opt.label })
  elseif opt.test_name then
    vim.list_extend(args, { "-R", opt.test_name })
  end

  if opt.fargs and #opt.fargs > 0 then
    vim.list_extend(args, opt.fargs)
  elseif type(opt.args) == "table" then
    vim.list_extend(args, opt.args)
  elseif opt.args then
    table.insert(args, opt.args)
  end

  utils.run(ctest_command, config.env_script, env, args, config.cwd, config.runner, callback)
end

function ctest.stop()
  if not ctest.job or ctest.job.is_shut_down then
    return
  end
  ctest.job:shutdown(1, 9)

  for _, pid in ipairs(vim.api.nvim_get_proc_children(ctest.job.pid)) do
    vim.loop.kill(pid, 9)
  end
end

return ctest
