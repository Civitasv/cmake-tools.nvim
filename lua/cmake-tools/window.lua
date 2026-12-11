local function create_window(title)
  local max_width = math.max(20, vim.o.columns - 4)
  local max_height = math.max(5, vim.o.lines - 4)
  local width = math.min(80, max_width)
  local height = math.min(20, max_height)
  local row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1)
  local col = math.max(0, math.floor((vim.o.columns - width) / 2))
  local bufnr = vim.api.nvim_create_buf(false, false)

  local win_id = vim.api.nvim_open_win(bufnr, true, {
    relative = "editor",
    width = width,
    height = height,
    row = row,
    col = col,
    style = "minimal",
    border = "rounded",
    title = title,
    title_pos = "center",
  })

  return {
    bufnr = bufnr,
    win_id = win_id,
  }
end

local M = {
  win_id = nil,
  bufh = nil,
  content = nil,
  on_save = nil,
  on_exit = nil,
  title = "",
}

function M.set_content(str)
  local lines = {}
  for s in str:gmatch("[^\r\n]+") do
    table.insert(lines, s)
  end
  M.content = lines
end

function M.is_open()
  return M.win_id ~= nil and vim.api.nvim_win_is_valid(M.win_id)
end

function M.close_menu()
  vim.api.nvim_win_close(M.win_id, true)

  M.win_id = nil
  M.bufh = nil
end

function M.save()
  local str = ""
  local lines = vim.api.nvim_buf_get_lines(M.bufh, 0, -1, true)
  for _, v in ipairs(lines) do
    str = str .. v .. "\n"
  end
  if M.on_save ~= nil and type(M.on_save) == "function" then
    M.on_save(str)
  end
end

function M.exit()
  local str = ""
  local lines = vim.api.nvim_buf_get_lines(M.bufh, 0, -1, true)
  for _, v in ipairs(lines) do
    str = str .. v .. "\n"
  end
  if M.on_exit ~= nil and type(M.on_exit) == "function" then
    M.on_exit(str)
  end
end

function M.open()
  local win_info = create_window(M.title)

  M.win_id = win_info.win_id
  M.bufh = win_info.bufnr

  vim.wo[M.win_id].number = true
  vim.api.nvim_buf_set_name(M.bufh, "cmake-tools.env-config")
  vim.api.nvim_buf_set_lines(M.bufh, 0, #M.content, false, M.content)
  vim.bo[M.bufh].filetype = "lua"
  vim.bo[M.bufh].buftype = "acwrite"
  vim.bo[M.bufh].bufhidden = "delete"

  vim.keymap.set("n", "q", function()
    M.toggle_window()
  end, { silent = true, buffer = M.bufh })

  vim.keymap.set("n", "<ESC>", function()
    M.toggle_window()
  end, { silent = true, buffer = M.bufh })

  vim.bo[M.bufh].modified = false
  local function save_changes()
    if vim.bo[M.bufh].modified then
      M.save()
      vim.bo[M.bufh].modified = false
    end
  end

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "BufWriteCmd" }, {
    buffer = M.bufh,
    callback = save_changes,
  })

  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = M.bufh,
    callback = function()
      save_changes()
      M.exit()
    end,
  })
end

function M.toggle_window()
  if M.is_open() then
    M.close_menu()
    return
  end

  M.open()
end

return M
