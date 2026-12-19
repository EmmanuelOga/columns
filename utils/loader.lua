-- serialize and load a lua table. Uses a sandbox for security.
local LFS = love.filesystem
local sandbox = require('utils.sandbox')
local serialize = require('utils.serialize')

local M = {
  report = print, -- where failed writes are reported (tests replace it)
}

-- writes text to the save directory's file name. Returns true, or false and the error, which
-- is also printed: a failed write never stops the game.
local function writeFile(name, text)
  local ok, written, message = pcall(LFS.write, name, text)
  if ok and written then return true end
  local err = tostring(ok and message or written)
  M.report("Could not save " .. name .. ": " .. err)
  return false, err
end

-- serializes table and saves it to the name file (see writeFile for the result).
local function saveTable(name, table)
  return writeFile(name, 'return ' .. serialize(table))
end

-- looks for file name and loads it using a sandbox.
local function loadTable(name)
  return LFS.getInfo(name, "file") and sandbox(LFS.read(name), "@" .. name)
end

M.writeFile = writeFile
M.saveTable = saveTable
M.loadTable = loadTable
return M
