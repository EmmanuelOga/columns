-- tools.levelstats.source: level files of a directory (levels/ by default, or a directory of
-- proposed levels), loaded in the game's sandbox (game.levelLoader.compile), so a proposal is
-- exactly what the game would load if the file were moved to levels/.
--
--   source.path(dir, number)    dir/NNN.lua or dir/endless.lua
--   source.load(dir, number)    -> the level table (cached), or an error
--   source.exists(dir, number)
--   source.list(dir)            -> the level numbers of dir, sorted

local loader = require("game.levelLoader")
local files  = require("game.files")

local source = {}

local cache = {}

function source.path(dir, number)
  if number == "endless" then return dir .. "/endless.lua" end
  return string.format("%s/%03d.lua", dir, number)
end

function source.exists(dir, number)
  return files.exists(source.path(dir, number))
end

function source.load(dir, number)
  local path = source.path(dir, number)
  if cache[path] == nil then
    local text = files.read(path)
    if not text then error("levelstats: no level file " .. path, 0) end
    local chunk, err = loadstring(text, "@" .. path)
    if not chunk then error(err, 0) end
    cache[path] = loader.compile(chunk)
  end
  return cache[path]
end

function source.list(dir)
  local out = {}
  for _, name in ipairs(files.list(dir)) do
    local digits = string.match(name, "^(%d+)%.lua$")
    if digits then out[#out + 1] = tonumber(digits) end
  end
  table.sort(out)
  return out
end

return source
