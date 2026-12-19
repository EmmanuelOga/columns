-- tests.support.levels: the real level files loaded without love, the way the game loads them
-- (game.levelLoader's sandbox) but read with io. Run from the repository root.
--
--   levels.NUMBERS          -> { 1, 2, ..., "endless" } (every levels/NNN.lua found, then endless)
--   levels.load(number)     -> the level table (cached; levels are immutable configuration)

local loader = require("game.levelLoader")

local levels = {}

local cache = {}

function levels.source(number)
  local path = loader.path(number)
  local f = io.open(path, "r")
  if not f then return nil end
  local source = f:read("*a")
  f:close()
  return source, path
end

function levels.load(number)
  if cache[number] == nil then
    local source, path = levels.source(number)
    if not source then error("tests.support.levels: no level " .. tostring(number)) end
    cache[number] = loader.compile(assert(loadstring(source, "@" .. path)))
  end
  return cache[number]
end

levels.NUMBERS = {}
for n = 1, 999 do
  if not levels.source(n) then break end
  levels.NUMBERS[#levels.NUMBERS + 1] = n
end
levels.NUMBERS[#levels.NUMBERS + 1] = "endless"

return levels
