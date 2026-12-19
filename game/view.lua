-- game.view: small pure helpers for what the game screen shows of a core.sim state (no love),
-- used by game.frame. Read-only: nothing here changes the state.

local cell  = require("core.cell")
local board = require("core.board")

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

-- The timer window: its segments (green, falling, red), the largest number it shows, and
-- whether the countdown is in its last, red, segments (the window flashes, the alarm sounds).
view.TIMER = { SEGMENTS = { 7, 6, 4 }, MAX_TIME = 110, MAX_SHOWN = 99.99 }

function view.timerShown(time)
  if not time or time > view.TIMER.MAX_SHOWN then return view.TIMER.MAX_SHOWN end
  return time
end

function view.timerCritical(time)
  local seg = view.TIMER.SEGMENTS
  return view.timerShown(time) / view.TIMER.MAX_SHOWN < (seg[1] - 1) / (seg[1] + seg[2] + seg[3])
end

-- a cleared cell keeps its full size (with the destroy highlight) for this part of the
-- clearing phase, then shrinks away.
view.VANISH_HOLD = 0.6

return view
