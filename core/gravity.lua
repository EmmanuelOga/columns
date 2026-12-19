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

error("core.gravity: not implemented yet (see the contract above and tests/core)")
