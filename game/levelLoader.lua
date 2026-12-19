local K = require("game.constants")
local gems = require("columns.gems")
local columns = require("columns.columns")
local helpers = require("game.levelHelpers")

local random = math.random

-- The names a level file can see. Levels are plain Lua files that return a
-- table; they run in this environment instead of the global one.
local function levelEnv(board)
  return {
    -- game modules and helpers
    K = K,
    gems = gems,
    columns = columns,
    probability = helpers.probability,
    mapParser = helpers.mapParser,
    random = random,
    board = board,

    -- standard library
    math = math,
    string = string,
    table = table,
    ipairs = ipairs,
    pairs = pairs,
    tostring = tostring,
    tonumber = tonumber,
    type = type,
  }
end

-- Loads a level by number (or "endless"). Returns false when there is no such
-- level. board may be nil when the caller only wants to read the level's
-- fields (its name, or whether it exists).
local function levelLoader(board, number)
  local source

  if number == "endless" then
    source = 'levels/endless.lua'
  else
    source = string.format('levels/%03d.lua', number)
  end

  print("looking for: ", source)
  if not love.filesystem.getInfo(source, "file") then
    return false
  end

  -- love.filesystem.load raises syntax errors itself; both they and runtime
  -- errors carry the level's file name and line.
  local chunk = love.filesystem.load(source)
  setfenv(chunk, levelEnv(board))

  local level = chunk()

  -- the level's newColumn receives a fresh column of three random normal gems.
  local levelNewColumn = level.newColumn
  level.newColumn = function()
    return levelNewColumn(columns{
      board = board,
      gems.normal{color = random(K.NUM_GEMS)},
      gems.normal{color = random(K.NUM_GEMS)},
      gems.normal{color = random(K.NUM_GEMS)},
    })
  end

  level.initBoard = function(board)
    if board and level.boardMap then helpers.mapParser(board, level.boardMap()) end
    return board
  end

  return level
end

return levelLoader
