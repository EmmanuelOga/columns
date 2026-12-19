-- core.gravity: let everything that can fall, fall. Mutates the board.
--
--   gravity.apply(b) -> moves
--
-- Each column is handled on its own, bottom to top. Pinned cells (walls and pinned normal
-- gems, see cell.pinned) never move and nothing passes through them, so they split the
-- column into segments; inside a segment the falling cells keep their order and end up
-- packed against the segment's bottom. The segments are recomputed from the board on
-- every call (clearing a pinned gem merges two segments).
--
-- moves = { { x = x, from = y0, to = y1, cell = c }, ... } for every cell that changed row
-- (to > from always), in unspecified order; {} when nothing moved.


local cell  = require("core.cell")
local board = require("core.board")

local gravity = {}

function gravity.apply(b)
  local moves = {}
  for x = 1, b.w do
    local floor = b.h -- the lowest free row of the current segment
    for y = b.h, 1, -1 do
      local c = board.get(b, x, y)
      if cell.pinned(c) then
        floor = y - 1
      elseif cell.falls(c) then
        if y ~= floor then
          board.set(b, x, floor, c)
          board.set(b, x, y, cell.HOLE)
          moves[#moves + 1] = { x = x, from = y, to = floor, cell = c }
        end
        floor = floor - 1
      end
    end
  end
  return moves
end

return gravity
