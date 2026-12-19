-- game.skins.chill.layout: Chill's own layout. Pure Lua (no love).
--
--   chillLayout.compute(base) -> L   base: game.skins.layout.compute's table (its w, h, dpi and
--                                    board size are used); L has the same structure
--
-- The board is centred on the screen with a HUD column on either side, both of a fixed width in
-- cells, so the composition stays together however wide the window is (nothing is placed from
-- the screen's edges, nothing is pushed off the top on a very wide window). The cell is an
-- integer number of units fitted to the height (and to the width when the window is narrow).
--   left:  the timer (on a timer level), the level's name and message, the info lines
--   right: the score, the next piece, the colour statistics

local chillLayout = {}

local floor, max, min = math.floor, math.max, math.min

chillLayout.SIDE = 7.5     -- a HUD column's width, in cells
chillLayout.GAP = 1.5      -- between the board and a column, in cells
chillLayout.MARGIN = 0.8   -- at least this between a column and the screen's edge, in cells

local function rect(x, y, w, h) return { x = x, y = y, w = max(0, w), h = max(0, h) } end

function chillLayout.compute(base)
  local w, h, dpi = base.w, base.h, base.dpi or 1
  local B = base.board
  local visible = B.rows - B.hidden
  local across = B.cols + 2 * (chillLayout.SIDE + chillLayout.GAP + chillLayout.MARGIN)
  local cell = max(4, floor(min(h * 0.9 / visible, w / across)))
  local bw, bh = cell * B.cols, cell * visible
  -- (whole device pixels)
  local bx = floor((w - bw) / 2 * dpi + 0.5) / dpi
  local by = floor((h - bh) / 2 * dpi + 0.5) / dpi

  local gap = floor(chillLayout.GAP * cell + 0.5)
  local room = (w - bw) / 2 - gap - chillLayout.MARGIN * cell
  local colW = floor(max(cell * 2, min(chillLayout.SIDE * cell, room)))
  local leftX, rightX = bx - gap - colW, bx + bw + gap
  local top = by

  local hud = {}
  hud.score = { x = rightX + colW, y = top }
  hud.scoreBox = rect(rightX, top, colW, 2.4 * cell) -- (Chill writes the score left-aligned in here)
  hud.next = rect(rightX, top + 3.2 * cell, colW, 5.6 * cell)
  hud.stats = rect(rightX, top + 10.4 * cell, colW, 7.4 * cell)
  hud.timer = rect(leftX, top, colW, 3.2 * cell)
  hud.level = rect(leftX, top + 4.2 * cell, colW, 7.6 * cell)
  hud.info = rect(leftX, top + 12.8 * cell, colW, bh - 12.8 * cell)
  hud.levelNoTimer = rect(leftX, top, colW, 9.4 * cell)
  hud.infoNoTimer = rect(leftX, top + 10.6 * cell, colW, bh - 10.6 * cell)

  return {
    w = w, h = h, dpi = dpi,
    cell = cell,
    board = { x = bx, y = by, w = bw, h = bh, cols = B.cols, rows = B.rows, hidden = B.hidden, danger = B.danger },
    hud = hud,
    shake = w / 50,
    playfield = { border = leftX, w = rightX + colW - leftX, h = bh, top = top },
  }
end

return chillLayout
