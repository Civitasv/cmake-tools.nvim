-- Own the editor working directory and its associated Config/session.
-- Explicit source directory selection remains on Config for v1 compatibility.
local Config = require("cmake-tools.config")
local session = require("cmake-tools.session")
local utils = require("cmake-tools.utils")

---@class cmake.ProjectContext
---@field settings Const
---@field editor_cwd string
---@field config Config
local Project = {}
Project.__index = Project

function Project.setup(settings)
  session.setup(settings)
end

---@param settings Const
---@return cmake.ProjectContext
function Project.new(settings)
  local config = Config:new(settings)
  local editor_cwd = vim.loop.cwd()
  return setmetatable({
    settings = settings,
    editor_cwd = editor_cwd,
    config = session.update(config, session.load(editor_cwd)),
  }, Project)
end

function Project:save()
  session.save(self.editor_cwd, self.config)
end

---Save the old session before replacing the current editor project.
---The editor cwd is deliberately distinct from the selected CMake source root.
---@param editor_cwd string
---@return boolean changed
function Project:switch(editor_cwd)
  if editor_cwd == self.editor_cwd then
    return false
  end

  self:save()
  self.editor_cwd = editor_cwd
  self.config = Config:new(self.settings)
  if utils.get_cmake_configuration(self.config.cwd):is_ok() then
    self.config = session.update(self.config, session.load(editor_cwd))
  end
  return true
end

return Project
