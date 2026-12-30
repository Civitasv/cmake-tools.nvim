local M = {}

local HEADER = string.rep("=", 40)

local function write_line(...)
  local parts = {}
  for i = 1, select("#", ...) do
    table.insert(parts, tostring(select(i, ...)))
  end
  io.stdout:write(table.concat(parts, "\t") .. "\n")
  io.stdout:flush()
end

local function format_value(value)
  return vim.inspect(value)
end

local function fail_assertion(message, user_msg)
  local text = user_msg and (tostring(user_msg) .. "\n" .. message) or message
  error(text, 3)
end

local function build_assert()
  local a = {}

  function a.equals(expected, actual, msg)
    if expected ~= actual then
      fail_assertion(
        string.format(
          "Expected objects to be equal.\nPassed in:\n%s\nExpected:\n%s",
          format_value(actual),
          format_value(expected)
        ),
        msg
      )
    end
  end

  a.equal = a.equals

  function a.not_equals(unexpected, actual, msg)
    if unexpected == actual then
      fail_assertion(
        string.format(
          "Expected objects to not be equal.\nPassed in:\n%s\nDid not expect:\n%s",
          format_value(actual),
          format_value(unexpected)
        ),
        msg
      )
    end
  end

  a.is_not_equal = a.not_equals

  function a.same(expected, actual, msg)
    if not vim.deep_equal(expected, actual) then
      fail_assertion(
        string.format(
          "Expected objects to be the same.\nPassed in:\n%s\nExpected:\n%s",
          format_value(actual),
          format_value(expected)
        ),
        msg
      )
    end
  end

  function a.is_true(value, msg)
    if value ~= true then
      fail_assertion(string.format("Expected boolean true, got %s", format_value(value)), msg)
    end
  end

  function a.is_false(value, msg)
    if value ~= false then
      fail_assertion(string.format("Expected boolean false, got %s", format_value(value)), msg)
    end
  end

  function a.is_nil(value, msg)
    if value ~= nil then
      fail_assertion(string.format("Expected nil, got %s", format_value(value)), msg)
    end
  end

  function a.is_not_nil(value, msg)
    if value == nil then
      fail_assertion("Expected non-nil value, got nil", msg)
    end
  end

  function a.is_function(value, msg)
    if type(value) ~= "function" then
      fail_assertion(string.format("Expected function, got %s", format_value(value)), msg)
    end
  end

  function a.is_truthy(value, msg)
    if not value then
      fail_assertion(string.format("Expected truthy value, got %s", format_value(value)), msg)
    end
  end

  a.truthy = a.is_truthy
  a.are = { equal = a.equals, same = a.same }

  return setmetatable(a, {
    __call = function(_, cond, msg)
      if not cond then
        fail_assertion("Assertion failed!", msg)
      end
      return cond
    end,
  })
end

function M.run(file)
  file = file:gsub("\\", "/")
  write_line("")
  write_line(HEADER)
  write_line("Testing: ", file)

  local loaded, load_err = loadfile(file)
  if not loaded then
    write_line(HEADER)
    write_line("FAILED TO LOAD FILE")
    write_line(load_err)
    write_line(HEADER)
    return vim.cmd("2cq")
  end

  local results = { pass = {}, fail = {}, errs = {} }
  local current_description = {}
  local current_before_each = {}
  local current_after_each = {}

  local function run_hooks(hooks)
    for _, list in ipairs(hooks) do
      for _, fn in ipairs(list) do
        fn()
      end
    end
  end

  local function call_inner(desc, fn)
    table.insert(current_description, desc)
    local desc_stack = vim.deepcopy(current_description)
    current_before_each[#current_description] = {}
    current_after_each[#current_description] = {}
    local ok, err = xpcall(fn, function(msg)
      return tostring(msg) .. "\n" .. debug.traceback("", 2)
    end)
    current_before_each[#current_description] = nil
    current_after_each[#current_description] = nil
    table.remove(current_description)
    return ok, err, desc_stack
  end

  local function inner_describe(desc, fn)
    local ok, err, desc_stack = call_inner(desc, fn)
    if not ok then
      table.insert(results.errs, { descriptions = desc_stack, msg = err })
    end
  end

  describe = function(desc, fn)
    local prev = describe
    describe = inner_describe
    local ok, err, desc_stack = call_inner(desc, fn)
    describe = prev
    if not ok then
      table.insert(results.errs, { descriptions = desc_stack, msg = err })
    end
  end

  before_each = function(fn)
    table.insert(current_before_each[#current_description], fn)
  end

  after_each = function(fn)
    table.insert(current_after_each[#current_description], fn)
  end

  it = function(desc, fn)
    local hook_ok, hook_err = xpcall(function()
      run_hooks(current_before_each)
    end, function(msg)
      return tostring(msg) .. "\n" .. debug.traceback("", 2)
    end)

    local ok, err, desc_stack
    if hook_ok then
      ok, err, desc_stack = call_inner(desc, fn)
    else
      table.insert(current_description, desc)
      desc_stack = vim.deepcopy(current_description)
      table.remove(current_description)
      ok, err = false, hook_err
    end

    local after_ok, after_err = xpcall(function()
      run_hooks(current_after_each)
    end, function(msg)
      return tostring(msg) .. "\n" .. debug.traceback("", 2)
    end)
    if ok and not after_ok then
      ok, err = false, after_err
    end

    local label = table.concat(desc_stack, " ")
    if ok then
      table.insert(results.pass, { descriptions = desc_stack })
      write_line("Success", "||", label)
    else
      table.insert(results.fail, { descriptions = desc_stack, msg = err })
      write_line("Fail", "||", label)
      write_line("            " .. tostring(err):gsub("\n", "\n            "))
    end
  end

  pending = function(desc)
    local stack = vim.deepcopy(current_description)
    table.insert(stack, desc)
    write_line("Pending", "||", table.concat(stack, " "))
  end

  assert = build_assert()

  loaded()

  write_line("")
  write_line("Success: ", #results.pass)
  write_line("Failed : ", #results.fail)
  write_line("Errors : ", #results.errs)
  write_line(HEADER)

  if #results.errs ~= 0 then
    write_line("Unexpected error:", vim.inspect(results.errs))
    return vim.cmd("2cq")
  elseif #results.fail > 0 then
    write_line("Tests Failed. Exit: 1")
    return vim.cmd("1cq")
  end
  return vim.cmd("0cq")
end

return M
