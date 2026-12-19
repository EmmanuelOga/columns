-- game.levelLoader: loads a level file (levels/NNN.lua or levels/endless.lua).
--
--   levelLoader(number)        -> the level table, or false when there is no such level
--   levelLoader.path(number)   -> the file name of a level
--   levelLoader.compile(chunk) -> runs a compiled level chunk in the level environment
--   levelLoader.env()          -> a fresh level environment
--   levelLoader.list()         -> the numbers of the level files in levels/, sorted
--   levelLoader.numbers(names) -> the same from a list of file names (pure)
--   levelLoader.after(n, list) -> the number of the level after n, or nil after the last
--
-- Level files are plain Lua returning a table in the core.sim level format (see the header of
-- core/sim.lua) plus the presentation fields name, message, music, background and number.
-- They run sandboxed in the environment below instead of the global one. newPiece and
-- checkObjectives must be pure (core.sim's rules): math.random is not available to them, the
-- piece generator is ctx.random.
--
-- No float is involved in choosing pieces: odds are integer draws. (The old helper drew a float
-- x in [0, 1) and tested x < n / m; ctx.random(m) <= n takes the same draw and is true for
-- exactly the same generator states, so every level deals the same pieces as before.)
--
-- Names a level can see besides a few standard ones:
--   cell                         core.cell
--   chance(ctx, piece, list)     list = { odds1, kind1, fn1, odds2, kind2, fn2, ... }, odds a
--                                string "n in m" (integers, 1 <= n <= m). Tries the entries in
--                                order; the first whose chance hits (ctx.random(m) <= n, one
--                                draw per entry tried) runs and the rest are skipped. kind "normal" calls
--                                fn(i) with the index of the first normal gem of piece (and
--                                does nothing when there is none); kind "any" calls
--                                fn(ctx.random(3)). The old game's probability helper.
--   pick(ctx, list)              a random element of list
-- Pure Lua (no love): levelLoader(number) and list() read the levels/ directory through
-- game.files (plain io by default; love.filesystem in LÖVE, installed by main.lua), so the game,
-- the tests and every front end load levels with this one loader. A level is a file
-- levels/NNN.lua (three digits or more, as path() names it): adding levels/016.lua is enough to
-- add a level.

local cell = require("core.cell")
local files = require("game.files")

local loader = {}

-- "n in m" -> n, m
function loader.odds(text)
  local n, m = string.match(tostring(text), "^%s*(%d+)%s+in%s+(%d+)%s*$")
  n, m = tonumber(n), tonumber(m)
  if not n or n < 1 or n > m then error("game.levelLoader: odds must read \"n in m\", got " .. tostring(text), 3) end
  return n, m
end

function loader.chance(ctx, piece, list)
  for i = 1, #list, 3 do
    local odds, kind, fn = list[i], list[i + 1], list[i + 2]
    local n, m = loader.odds(odds)
    if ctx.random(m) <= n then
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

-- the level numbers in a list of file names of the levels directory, sorted: the names path()
-- gives a number (so "7.lua", "endless.lua" or "notes.txt" are not levels).
function loader.numbers(names)
  local out = {}
  for _, name in ipairs(names) do
    local digits = name:match("^(%d+)%.lua$")
    local n = digits and tonumber(digits)
    if n and n > 0 and loader.path(n) == "levels/" .. name then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

function loader.list()
  return loader.numbers(files.list("levels"))
end

-- the number of the level that follows level number in list (loader.list() by default), or
-- nil when it is the last one (or the endless mode).
function loader.after(number, list)
  if type(number) ~= "number" then return nil end
  for _, n in ipairs(list or loader.list()) do
    if n > number then return n end
  end
end

function loader.compile(chunk)
  setfenv(chunk, loader.env())
  return chunk()
end

-- board is no longer an argument: callers that only read a level's fields (its name, or
-- whether it exists) get the same table as the game.
local function load(number)
  local path = loader.path(number)
  local source = files.read(path)
  if not source then return false end
  -- syntax errors and runtime errors both carry the level's file name and line.
  local chunk, err = loadstring(source, "@" .. path)
  if not chunk then error(err, 0) end
  return loader.compile(chunk)
end

return setmetatable(loader, { __call = function(_, number) return load(number) end })
