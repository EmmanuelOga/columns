-- game.loveFiles: game.files on love.filesystem (LÖVE only): reads see the game's source and the
-- save directory, writes go to the save directory. main.lua installs it: files.use(loveFiles).
local LF = love.filesystem

local loveFiles = {}

function loveFiles.read(path)
  if not LF.getInfo(path, "file") then return nil end
  return (LF.read(path)) -- (read also returns the size)
end

function loveFiles.write(path, text)
  local ok, written, message = pcall(LF.write, path, text)
  if ok and written then return true end
  return nil, tostring(ok and message or written)
end

function loveFiles.exists(path) return LF.getInfo(path) ~= nil end
function loveFiles.list(dir) return LF.getDirectoryItems(dir) end
function loveFiles.mkdir(dir) LF.createDirectory(dir) end
function loveFiles.remove(path) LF.remove(path) end

return loveFiles
