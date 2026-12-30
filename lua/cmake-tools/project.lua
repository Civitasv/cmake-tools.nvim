-- Own the editor working directory and its associated Config/session.
-- Explicit source directory selection remains on Config for v1 compatibility.
local Config = require("cmake-tools.config")
local Types = require("cmake-tools.types")
local session = require("cmake-tools.session")
local utils = require("cmake-tools.utils")

---@class cmake.ProjectContext
---@field settings Const
---@field editor_cwd string
---@field config Config
---@field revision integer
local Project = {}
Project.__index = Project

---@param settings Const
function Project.setup(settings)
  session.setup(settings)
end

---@param settings Const
---@return cmake.ProjectContext
function Project.new(settings)
  local config = Config:new(settings)
  local editor_cwd = vim.uv.cwd()
  return setmetatable({
    settings = settings,
    editor_cwd = editor_cwd,
    revision = 0,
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

  if
    utils.get_cmake_configuration(self.config.cwd).code == Types.SUCCESS
    or session.exists(self.editor_cwd)
  then
    self:save()
  end
  self:invalidate()
  self.editor_cwd = editor_cwd
  self.config = session.update(Config:new(self.settings), session.load(editor_cwd))
  return true
end

---Invalidate continuations when the user selects another source/build directory.
function Project:invalidate()
  self.revision = self.revision + 1
end

---@class cmake.Snapshot
---@field context cmake.ProjectContext
---@field config Config
---@field revision integer
---@field source_dir string
---@field build_dir? string

---Capture identity without freezing selections that a workflow legitimately changes.
---@param include_build_dir? boolean
---@return cmake.Snapshot
function Project:snapshot(include_build_dir)
  return {
    context = self,
    config = self.config,
    revision = self.revision,
    source_dir = self.config.cwd,
    build_dir = include_build_dir and self.config:build_directory_path() or nil,
  }
end

---@param snapshot cmake.Snapshot
---@return boolean
function Project:is_current(snapshot)
  return snapshot.context == self
    and snapshot.config == self.config
    and snapshot.revision == self.revision
    and snapshot.source_dir == self.config.cwd
    and (not snapshot.build_dir or snapshot.build_dir == self.config:build_directory_path())
end

return Project
