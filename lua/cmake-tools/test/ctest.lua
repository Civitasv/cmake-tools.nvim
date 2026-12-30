local Job = require("cmake-tools.job")
local utils = require("cmake-tools.utils")

---@class cmake.CTestEntry
---@field name string
---@field labels string[]

---@class cmake.CTestLabelCount
---@field label string
---@field count integer

---@class cmake.CTestRunOpts
---@field preset? string
---@field build_dir? string
---@field label? string
---@field test_name? string
---@field fargs? string[]
---@field args? string|string[]

local ctest = {
  ---@type cmake.Job?
  job = nil,
}

---@param build_dir string
---@param preset_name? string
---@param callback fun(tests: cmake.CTestEntry[])
---@param ctest_command? string
---@param cwd? string
function ctest.list_all_tests(build_dir, preset_name, callback, ctest_command, cwd)
  local args
  if preset_name then
    args = { "--preset", preset_name, "--show-only=json-v1" }
  else
    args = { "--test-dir", build_dir, "--show-only=json-v1" }
  end

  local ok, job_or_err = pcall(Job.start, {
    command = ctest_command or "ctest",
    args = args,
    cwd = cwd,
    on_exit = function(j, _, _)
      local json_data = table.concat(j:result(), "")
      local decoded, result = pcall(vim.json.decode, json_data)
      if not decoded or type(result) ~= "table" or type(result.tests) ~= "table" then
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
    end,
  })
  if not ok then
    callback({})
    return
  end
  ctest.job = job_or_err
end

--- Collect all labels from test objects with counts
---@param tests cmake.CTestEntry[]
---@return cmake.CTestLabelCount[] sorted list of labels with their test counts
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

---@param ctest_command string
---@param env cmake.Environment
---@param config Config
---@param opt? cmake.CTestRunOpts
---@param callback? cmake.Callback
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

  local extra_args = config and config.base_settings and config.base_settings.ctest_extra_args
  if type(extra_args) == "table" and #extra_args > 0 then
    vim.list_extend(args, extra_args)
  end

  if opt.fargs and #opt.fargs > 0 then
    vim.list_extend(args, opt.fargs)
  elseif type(opt.args) == "table" then
    vim.list_extend(args, opt.args)
  elseif type(opt.args) == "string" and opt.args ~= "" then
    table.insert(args, opt.args)
  end

  utils.run(ctest_command, config.env_script, env, args, config.cwd, config.runner, callback)
end

function ctest.stop()
  if not ctest.job or ctest.job.is_shutdown then
    return
  end
  ctest.job:stop()
end

return ctest
