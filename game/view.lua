-- game.view: what the game screen shows, derived from the core.sim state. Pure (no love), so
-- it can be unit tested; nothing here is cached between calls, so it works the same on a
-- state restored from a snapshot. Read-only: nothing here changes the state.

local cell  = require("core.cell")
local board = require("core.board")
local anim  = require("game.anim")

local view = {}

-- The timer window shows a number of "seconds" that starts at maxTime (K.TIMER.MAX_TIME, 110
-- in the old game) and went down by countDownSpeed per second. The sim counts from
-- countdownStart (6600 = 110 * 60) down by countDownSpeed per tick, so at 60 ticks per
-- second the same level takes the same time to empty the timer.
function view.countdownDisplay(countdown, countdownStart, maxTime)
  if not countdown then return nil end
  return math.max(0, countdown) / countdownStart * maxTime
end

-- the danger zone (top rows, where a piece spawns) has something in it.
function view.danger(b, rows)
  for y = 1, math.min(rows, b.h) do
    for x = 1, b.w do
      if board.get(b, x, y) ~= cell.HOLE then return true end
    end
  end
  return false
end

-- percentage of each colour among the normal gems on the board (the Stats window).
function view.colorStats(b, colors)
  local stats, count = {}, 0
  for i = 1, colors do stats[i] = 0 end
  for i = 1, b.w * b.h do
    local color = cell.color(b[i])
    if color > 0 and color <= colors then
      stats[color] = stats[color] + 1
      count = count + 1
    end
  end
  if count > 0 then
    for i = 1, colors do stats[i] = stats[i] * 100 / count end
  end
  return stats
end

-- whether the falling piece overlaps something (it spawned onto gems): the game blinks it.
function view.pieceFits(state)
  local p = state.piece
  if not p then return true end
  for i = 0, 2 do
    if not board.isFree(state.board, p.x, p.y + i) then return false end
  end
  return true
end

-- how far (0..1) the falling piece has slid towards the next row; alpha (0..1) is the part
-- of the next tick that has already elapsed. 0 when it cannot fall.
function view.fallProgress(state, alpha)
  local p = state.piece
  if state.phase ~= "falling" or not p then return 0 end
  if not board.isFree(state.board, p.x, p.y + 3) then return 0 end
  return math.min(1, ((state.fallCount or 0) + (alpha or 0)) / state.config.fallTicks)
end

-- a cleared cell keeps its full size (with the destroy highlight) for this part of the
-- clearing phase, then shrinks away.
view.VANISH_HOLD = 0.6

-- Everything the board renderer (game/render/gems/board.lua) draws, decided here so it can be
-- checked without love. state: the core.sim state; a: game.anim; now: state.tick plus alpha,
-- the elapsed part of the next tick (0..1); hidden: rows at the top that are not shown
-- (K.HIDDEN_LINES). Returns an array of items, in drawing order:
--   { source = "board",     cell, x, y, scale = 1, row }  a board cell where it is (row = y)
--   { source = "falling",   cell, x, y, scale = 1, row }  a board cell still sliding down to
--                                                        its row (y fractional, above row)
--   { source = "vanishing", cell, x, y, scale, p }       a cleared cell going away (the board
--                                                        has a hole there); scale 1 .. 0
--   { source = "flash",     cell, x, y, p }              a cleared gem that only lost a stay:
--                                                        the highlight over the board cell,
--                                                        no gem of its own
--   { source = "piece",     cell, x, y, scale = 1, blink, slot }  the falling piece, y
--                                                        fractional; blink when it overlaps
--                                                        the board (drawn every other frame)
-- y is a board row (1 = top). Board cells are only listed below the hidden rows; vanishing and
-- flash items in hidden rows are listed with hidden = true (their bomb arrows can reach the
-- visible rows).
function view.drawList(state, a, now, alpha, hidden)
  hidden = hidden or 0
  local items, b = {}, state.board
  for y = hidden + 1, b.h do
    for x = 1, b.w do
      local c = b[(y - 1) * b.w + x]
      if c ~= cell.HOLE then
        local row = anim.slideFrom(a, x, y, now)
        items[#items + 1] = { source = row and "falling" or "board", cell = c, x = x, y = row or y, scale = 1, row = y }
      end
    end
  end

  for _, v in ipairs(anim.vanishing(a, now)) do
    local item = { cell = v.cell, x = v.x, y = v.y, p = v.p, hidden = v.y <= hidden or nil }
    if v.stays then
      item.source = "flash"
    else
      item.source = "vanishing"
      item.scale = 1
      if v.p > view.VANISH_HOLD then item.scale = 1 - (v.p - view.VANISH_HOLD) / (1 - view.VANISH_HOLD) end
    end
    items[#items + 1] = item
  end

  local p = state.piece
  if p then
    local y, blink = p.y + view.fallProgress(state, alpha), not view.pieceFits(state)
    for i = 1, 3 do
      items[#items + 1] = { source = "piece", cell = p.cells[i], x = p.x, y = y + i - 1, scale = 1, blink = blink, slot = i }
    end
  end
  return items
end

return view
