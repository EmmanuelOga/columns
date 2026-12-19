-- game.skins.layout: where everything of the game screen is, computed from the screen size alone.
-- Pure Lua (no love). game.constants (K.update) builds its K.SINGLE rectangles and K.GEM_SIZE
-- from it, and the skin host hands the same table to the skin, so every skin agrees on where
-- the board is unless it declares a layout of its own (see game/skins/init.lua).
--
--   layout.compute(w, h, dpi) -> L      w, h: the screen in LÖVE's DPI-scaled units; dpi: device
--                                       pixels per unit (love.graphics.getDPIScale(), 1 if nil)
--
-- L = {
--   w, h, dpi,
--   cell,                         the side of a gem's square, in units (an integer)
--   board = { x, y, w, h,         the shown board's rectangle on screen
--             cols, rows,         its size in cells (rows: all the rows, hidden ones included)
--             hidden,             rows at the top that are not shown (the frame's y counts them)
--             danger },           rows of the danger zone at the top (where a piece spawns)
--   hud = { score = { x, y },     the top right corner of the score (it is right-aligned)
--           next, stats,          rectangles { x, y, w, h } of the windows of a level with a
--           timer, level, info,   timer ...
--           levelNoTimer,         ... and of a level without one (the timer's room is given to
--           infoNoTimer },        the level and info windows)
--   shake,                        units the screen moves at full shake (frame.shake = +-1)
--   playfield = { border, w, h, top }   the golden-ratio area the windows are laid out in
-- }
-- A gem at column x, row y of the frame (both may be fractional) has its top left corner at
--   board.x + (x - 1) * cell, board.y + (y - 1 - board.hidden) * cell.

local layout = {}

local PHI = (1 + math.sqrt(5)) / 2

layout.BOARD = { cols = 9, rows = 21, hidden = 0, danger = 3 }

function layout.compute(w, h, dpi)
  local B = layout.BOARD
  local visible = B.rows - B.hidden

  local border = w / 30
  local pfw = w - 2 * border      -- playfield width
  local pfh = pfw / PHI           -- playfield height, golden ratio
  local top = (h - pfh) / 2

  local cell = math.ceil(h * 0.98 / visible) -- gems are square
  local boardW, boardH = cell * B.cols, cell * visible

  local winOffset = top / 3
  local m = math.min(w, h)

  local hud = {}
  hud.score = { x = w - m / 16, y = 0 }
  hud.next = { x = border + pfw - (7 / PHI * cell), y = hud.score.y + top + m / 16, w = 7 / PHI * cell, h = 7 * cell }
  hud.stats = { x = border + pfw - (7 / PHI * cell), y = hud.next.y + hud.next.h + winOffset, w = 7 / PHI * cell, h = 7 * cell }
  hud.timer = { x = border, y = top, w = pfw - pfh, h = (pfw - pfh) / PHI * 3 / 5 }
  hud.level = { x = border, y = hud.timer.y + hud.timer.h + winOffset, w = pfw - pfh, h = (pfw - pfh) / PHI }
  hud.info = { x = border, y = hud.level.y + hud.level.h + winOffset, w = pfw - pfh, h = (pfw - pfh) / PHI }
  hud.levelNoTimer = { x = border, y = hud.timer.y, w = hud.level.w, h = hud.level.h }
  hud.infoNoTimer = { x = border, y = hud.levelNoTimer.y + hud.levelNoTimer.h + winOffset, w = hud.info.w, h = hud.info.h }

  local board = {
    x = (hud.level.x + hud.level.w + hud.next.x - boardW) / 2,
    y = (h - boardH) / 2,
    w = boardW, h = boardH,
    cols = B.cols, rows = B.rows, hidden = B.hidden, danger = B.danger,
  }

  return {
    w = w, h = h, dpi = dpi or 1,
    cell = cell, board = board, hud = hud,
    shake = w / 50,
    playfield = { border = border, w = pfw, h = pfh, top = top },
  }
end

return layout
