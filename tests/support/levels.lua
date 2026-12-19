-- tests.support.levels: the real level files, loaded by game.levelLoader (plain io through
-- game.files, the same sandbox as the game). Run from the repository root.
--
--   levels.NUMBERS          -> { 1, 2, ..., "endless" } (every levels/NNN.lua, then endless)
--   levels.load(number)     -> the level table (cached; levels are immutable configuration)

local loader = require("game.levelLoader")

local levels = {}

local cache = {}

function levels.load(number)
  if cache[number] == nil then
    local level = loader(number)
    if not level then error("tests.support.levels: no level " .. tostring(number)) end
    cache[number] = level
  end
  return cache[number]
end

levels.NUMBERS = loader.list()
levels.NUMBERS[#levels.NUMBERS + 1] = "endless"

return levels
