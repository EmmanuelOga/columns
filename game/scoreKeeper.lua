-- game.scoreKeeper: score, messages and stats as presentation of the core.sim state.
--
-- It computes nothing about the rules: the level's score is state.score (core.score). It adds
-- what the core does not keep: totals carried over from the previous levels of a run, keys
-- pressed, play time across rewinds (it keeps growing), rewinds and the time they went back.
-- The rolling number shown on screen is game.frame's (with baseScore()). Pure (no love); the
-- drawing is in game/render/scores.lua.
--
--   local keeper = scoreKeeper()
--   keeper.attach(state)        a level starts with this sim state; the totals of the state
--                               attached before are carried over when it played another
--                               level. A state of the same level (one restored from a
--                               snapshot by a rewind) replaces it: score and matches are the
--                               restored state's
--   keeper.keyPress()
--   keeper.rewound(back, lost)  one rewind happened: back ticks of game time rewound, lost
--                               ticks of play forgotten (they stay in the play time)
--   keeper.baseScore()          the score of the levels played before this one
--   keeper.totals()             -> see below
--   keeper.totalScore()
--   keeper.stats()              -> rows for the pause / next level screens
--   keeper.startMessages()      -> messages for the start of the level
--   keeper.clearedMessages(e)   -> messages, effects for a "cleared" event (call it right
--                                  after the sim.step that returned the event)
--
-- A message is { text = string, high = boolean }; high ones also go to the big on-screen
-- display. effects = { stripes = boolean } (a combo of 3 or more).

local board = require("core.board")
local cell  = require("core.cell")

local scoreKeeper = {}

scoreKeeper.TICKS_PER_SECOND = 60

local DIRS = { "vert", "horz", "upDiag", "downDiag" }
local LONG_NAMES = { vert = "Vertical", horz = "Horizontal", upDiag = "Up Diagonal", downDiag = "Down Diagonal" }

-- the old game's names for runs in several directions at once, by which of
-- vertical, horizontal, up diagonal and down diagonal took part.
local MULTI = {
  ["0101"] = "Horizontal + Diagonal!",
  ["0110"] = "Horizontal + Diagonal!",
  ["0111"] = "Horizontal + Cross!",
  ["0011"] = "Cross!",
  ["1100"] = "Cross!",
  ["1101"] = "Cross + Diagonal!",
  ["1110"] = "Cross + Diagonal!",
  ["1111"] = "Double Cross!",
  ["1001"] = "Diagonal + Vertical!",
  ["1010"] = "Vertical + Diagonal!",
  ["1011"] = "Cross + Vertical!",
}

-- Messages for one "cleared" event. combo is the score's running combo after the round
-- (state.score.combo), levelMatches state.score.levelMatches, selectedBefore and
-- selectedAfter the number of selected gems before and after the round.
function scoreKeeper.messagesFor(result, mins, combo, levelMatches, selectedBefore, selectedAfter)
  local out, effects = {}, { stripes = false }
  local function m(text, high) out[#out + 1] = { text = text, high = high or false } end

  local cells, long, present = {}, {}, {}
  for _, dir in ipairs(DIRS) do cells[dir] = {} end
  for _, run in ipairs(result.runs) do
    present[run.dir] = true
    for _, i in ipairs(run.cells) do cells[run.dir][i] = true end
    if mins[run.dir] and run.len > mins[run.dir] then long[run.dir] = true end
  end
  local count = {}
  for _, dir in ipairs(DIRS) do
    count[dir] = 0
    for _ in pairs(cells[dir]) do count[dir] = count[dir] + 1 end
  end

  for _, dir in ipairs(DIRS) do
    if long[dir] then m("Long " .. LONG_NAMES[dir] .. " Match!", true) end
  end
  if present.vert then m(count.vert .. " Vertical!") end
  if present.horz then m(count.horz .. " Horizontal!") end
  if present.upDiag or present.downDiag then m(count.upDiag + count.downDiag .. " Diagonal!") end

  if #result.runs + result.chains > 0 then
    if combo > 1 then m("COMBO " .. combo .. "X !!!", true) end
    effects.stripes = combo > 2
  end

  local key = ""
  for _, dir in ipairs(DIRS) do key = key .. (present[dir] and "1" or "0") end
  if MULTI[key] then m(MULTI[key], true) end

  if selectedAfter ~= selectedBefore then
    if selectedAfter == 0 then m("no selected gems left!") else m(selectedAfter .. " selected gems left.") end
  end

  if #result.cleared - result.burns > 0 then m(levelMatches .. " total gems matched.") end

  return out, effects
end

function scoreKeeper.timeString(seconds)
  if not seconds then return "00:00" end
  seconds = math.floor(seconds) -- whole seconds
  return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- rows for game/render/scores.lua: { "title", text }, { "data", label, value } or {} (a gap).
-- t is what keeper.totals() returns.
function scoreKeeper.statsRows(t)
  local tps = scoreKeeper.TICKS_PER_SECOND
  local stats = {}
  local function row(...) stats[#stats + 1] = { ... } end

  row("title", "Level Stats")
  row("data", "Level Play Time", scoreKeeper.timeString(t.levelTicks / tps))
  row("data", "Level Matches", t.levelMatches)
  if t.levelRewinds > 0 then
    row("data", "Level Rewinds", t.levelRewinds .. " (" .. scoreKeeper.timeString(t.levelRewound / tps) .. ")")
  end

  local seconds, kps = t.totalTicks / tps, 0
  if seconds > 0 then kps = math.ceil(t.keys / seconds * 100) / 100 end
  row()
  row("title", "Cumulative Stats")
  row("data", "Total Play Time", scoreKeeper.timeString(seconds))
  row("data", "Keys Pressed", t.keys .. " (" .. kps .. " K.P.S.)")
  if t.rewinds > 0 then
    row("data", "Rewinds", t.rewinds)
    row("data", "Time Rewound", scoreKeeper.timeString(t.rewound / tps))
  end

  row()
  row("data", "Total Matches", t.matches)

  local combos = {}
  for size, times in pairs(t.combos) do
    if times > 0 then combos[#combos + 1] = { size, times } end
  end
  table.sort(combos, function(a, b) return a[1] < b[1] end)
  for i, c in ipairs(combos) do
    if i > 6 then break end
    row("data", c[1] == 1 and "   * Normal" or "   * Combo" .. c[1] .. "X", c[2])
  end

  if t.multiple > 0 then row("data", "   * Simultaneous", t.multiple) end
  if t.longMatches > 0 then row("data", "   * Long Matches", t.longMatches) end

  row()
  row("data", "TOTAL SCORE", t.score)

  return stats
end

local function addCombos(into, combos, running)
  for size, times in pairs(combos) do into[size] = (into[size] or 0) + times end
  if running and running > 0 then into[running] = (into[running] or 0) + 1 end
end

local function new()
  local self = {}
  -- totals of the levels played before the current one.
  local base = { score = 0, matches = 0, ticks = 0, combos = {}, multiple = 0, longMatches = 0, rewinds = 0, rewound = 0 }
  local keys, state = 0, nil
  -- this level: ticks played in futures a rewind abandoned, rewinds and the ticks they went back.
  local lostTicks, levelRewinds, levelRewound = 0, 0, 0

  local function fold(s)
    local sc = s.score
    base.score = base.score + sc.score
    base.matches = base.matches + sc.matches
    base.ticks = base.ticks + s.tick + lostTicks
    base.rewinds = base.rewinds + levelRewinds
    base.rewound = base.rewound + levelRewound
    base.multiple = base.multiple + sc.multiple
    base.longMatches = base.longMatches + sc.longMatches
    addCombos(base.combos, sc.combos, sc.combo) -- a combo still running when the level ended counts
  end

  function self.attach(newState)
    if state and state.level ~= newState.level then
      fold(state)
      lostTicks, levelRewinds, levelRewound = 0, 0, 0
    end
    state = newState
  end

  function self.keyPress() keys = keys + 1 end

  function self.rewound(back, lost)
    levelRewinds = levelRewinds + 1
    levelRewound = levelRewound + (back or 0)
    lostTicks = lostTicks + (lost or 0)
  end

  function self.baseScore() return base.score end

  function self.totals()
    local sc = state and state.score or { score = 0, matches = 0, levelMatches = 0, combos = {}, combo = 0, multiple = 0, longMatches = 0 }
    local tick = (state and state.tick or 0) + lostTicks
    local combos = {}
    addCombos(combos, base.combos)
    addCombos(combos, sc.combos, sc.combo)
    return {
      score = base.score + sc.score,
      matches = base.matches + sc.matches,
      levelMatches = sc.levelMatches,
      levelTicks = tick,
      totalTicks = base.ticks + tick,
      keys = keys,
      combos = combos,
      multiple = base.multiple + sc.multiple,
      longMatches = base.longMatches + sc.longMatches,
      levelRewinds = levelRewinds,
      rewinds = base.rewinds + levelRewinds,
      levelRewound = levelRewound,
      rewound = base.rewound + levelRewound,
    }
  end

  function self.totalScore() return self.totals().score end

  function self.stats() return scoreKeeper.statsRows(self.totals()) end

  function self.startMessages()
    local selected = board.selectedCount(state.board)
    if selected > 0 then return { { text = selected .. " selected gems left.", high = false } } end
    return {}
  end

  function self.clearedMessages(event)
    local result = event.result
    local after = board.selectedCount(state.board)
    local before = after
    for _, c in ipairs(result.cleared) do
      if cell.selected(c.before) and not cell.selected(c.after) then before = before + 1 end
    end
    return scoreKeeper.messagesFor(result, state.level.mins, state.score.combo,
                                   state.score.levelMatches, before, after)
  end

  return self
end

return setmetatable(scoreKeeper, { __call = function() return new() end })
