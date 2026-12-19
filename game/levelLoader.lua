-- game.levelLoader: loads a level file (levels/NNN.lua or levels/endless.lua).
--
--   levelLoader(number)        -> the level table, or false when there is no such level
--   levelLoader.path(number)   -> the file name of a level
--   levelLoader.compile(chunk) -> runs a compiled level chunk in the level environment
--   levelLoader.env()          -> a fresh level environment
--
-- Level files are plain Lua returning a table in the core.sim level format (see the header of
-- core/sim.lua) plus the presentation fields name, message, music, background and number.
-- They run sandboxed in the environment below instead of the global one. newPiece and
-- checkObjectives must be pure (core.sim's rules): math.random is not available to them, the
-- piece generator is ctx.random.
--
-- Names a level can see besides a few standard ones:
--   cell                         core.cell
--   chance(ctx, piece, list)     list = { p1, kind1, fn1, p2, kind2, fn2, ... }. Tries the
--                                entries in order; the first whose chance hits (ctx.random()
--                                < p) runs and the rest are skipped. kind "normal" calls
--                                fn(i) with the index of the first normal gem of piece (and
--                                does nothing when there is none); kind "any" calls
--                                fn(ctx.random(3)). The old game's probability helper.
--   pick(ctx, list)              a random element of list
-- Only levelLoader(number) needs love (love.filesystem); the rest is pure.

local cell = require("core.cell")

local loader = {}

function loader.chance(ctx, piece, list)
  for i = 1, #list, 3 do
    local p, kind, fn = list[i], list[i + 1], list[i + 2]
    if ctx.random() < p then
      if kind == "any" then
        fn(ctx.random(3))
      else
        for k = 1, 3 do
          if cell.kind(piece[k]) == kind then fn(k); break end
        end
      end
      return
    end
  end
end

function loader.pick(ctx, list)
  return list[ctx.random(#list)]
end

function loader.env()
  local safeMath = {}
  for k, v in pairs(math) do
    if k ~= "random" and k ~= "randomseed" then safeMath[k] = v end
  end
  return {
    cell = cell,
    chance = loader.chance,
    pick = loader.pick,

    math = safeMath,
    string = string,
    table = table,
    ipairs = ipairs,
    pairs = pairs,
    tostring = tostring,
    tonumber = tonumber,
    type = type,
    error = error,
  }
end

function loader.path(number)
  if number == "endless" then return "levels/endless.lua" end
  return string.format("levels/%03d.lua", number)
end

function loader.compile(chunk)
  setfenv(chunk, loader.env())
  return chunk()
end

-- board is no longer an argument: callers that only read a level's fields (its name, or
-- whether it exists) get the same table as the game.
local function load(number)
  local source = loader.path(number)
  if not love.filesystem.getInfo(source, "file") then return false end
  -- love.filesystem.load raises syntax errors itself; both they and runtime errors carry the
  -- level's file name and line.
  return loader.compile(love.filesystem.load(source))
end

return setmetatable(loader, { __call = function(_, number) return load(number) end })
