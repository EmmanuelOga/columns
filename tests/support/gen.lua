-- tests.support.gen: generators and shrinkers of boards for the property tests and the fuzzer.
--
--   gen.cell(g, opts)        any cell: holes, normal gems of every colour with stays,
--                            bombs in all directions, pinned and selected flags, wilds,
--                            burn gems, obstacles, walls. opts.holes = one in n is a hole
--                            (default 3); opts.plain = only plain normal gems and holes.
--   gen.board(g, opts)       a random board, sizes from 1 x 1 up to opts.maxW x opts.maxH
--                            (default 9 x 12), 1 wide and 1 high included.
--   gen.mins(g)              minimum run lengths 1..5 per direction, any direction switched
--                            off (false) one time in four.
--   gen.shrinkBoard(b)       smaller boards: a row or a column removed, a cell made a hole,
--                            a cell simplified (bomb, stays, flags dropped).
--   gen.simplerCells(c)      simpler versions of one cell

local cell  = require("core.cell")
local board = require("core.board")

local gen = {}

local BOMB_LETTERS = "udlr1234"

function gen.bomb(g)
  local dirs = ""
  for i = 1, #BOMB_LETTERS do
    if g:oneIn(4) then dirs = dirs .. string.sub(BOMB_LETTERS, i, i) end
  end
  if dirs == "" then local i = g:int(1, 8); dirs = string.sub(BOMB_LETTERS, i, i) end
  return dirs
end

function gen.normal(g, opts)
  opts = opts or {}
  local o = { color = g:int(1, opts.colors or 6) }
  if not opts.plain then
    if g:oneIn(6) then o.stays = g:int(2, 4) end
    if g:oneIn(6) then o.bomb = gen.bomb(g) end
    if g:oneIn(8) then o.pinned = true end
    if g:oneIn(6) then o.selected = true end
  end
  return cell.normal(o)
end

function gen.cell(g, opts)
  opts = opts or {}
  if g:oneIn(opts.holes or 3) then return cell.HOLE end
  if opts.plain then return gen.normal(g, opts) end
  local r = g:int(1, 20)
  if r <= 13 then return gen.normal(g, opts)
  elseif r <= 15 then return cell.wild()
  elseif r <= 16 then return cell.burn()
  elseif r <= 18 then return cell.obstacle()
  else return cell.wall() end
end

function gen.board(g, opts)
  opts = opts or {}
  local w = g:oneIn(6) and 1 or g:int(1, opts.maxW or 9)
  local h = g:oneIn(6) and 1 or g:int(1, opts.maxH or 12)
  local b = board.new(w, h)
  local holes = g:int(2, 5)
  local colors = g:int(1, 6) -- few colours make long runs likely
  for i = 1, w * h do b[i] = gen.cell(g, { holes = holes, colors = colors, plain = opts.plain }) end
  return b
end

function gen.mins(g)
  local m = {}
  for _, d in ipairs{ "vert", "horz", "upDiag", "downDiag" } do
    if g:oneIn(4) then m[d] = false else m[d] = g:pick{ 1, 2, 3, 3, 3, 4, 5 } end
  end
  return m
end

function gen.simplerCells(c)
  local out = {}
  if c == cell.HOLE then return out end
  out[1] = cell.HOLE
  if cell.kind(c) == "normal" then
    if cell.bomb(c) ~= "" then out[#out + 1] = cell.withBomb(c, "") end
    if cell.stays(c) > 1 then out[#out + 1] = cell.withStays(c, 1) end
    local plain = cell.normal{ color = cell.color(c) }
    if plain ~= c then out[#out + 1] = plain end
    if cell.color(c) > 1 then out[#out + 1] = cell.normal{ color = 1 } end
  elseif c ~= cell.normal{ color = 1 } then
    out[#out + 1] = cell.normal{ color = 1 }
  end
  return out
end

local function without(b, dropX, dropY)
  local w = dropX and b.w - 1 or b.w
  local h = dropY and b.h - 1 or b.h
  local out = board.new(w, h)
  local ty = 0
  for y = 1, b.h do
    if y ~= dropY then
      ty = ty + 1
      local tx = 0
      for x = 1, b.w do
        if x ~= dropX then
          tx = tx + 1
          out[(ty - 1) * w + tx] = b[(y - 1) * b.w + x]
        end
      end
    end
  end
  return out
end

function gen.shrinkBoard(b)
  local out = {}
  if b.h > 1 then for y = 1, b.h do out[#out + 1] = without(b, nil, y) end end
  if b.w > 1 then for x = 1, b.w do out[#out + 1] = without(b, x, nil) end end
  for i = 1, b.w * b.h do
    for _, c in ipairs(gen.simplerCells(b[i])) do
      local copy = board.copy(b)
      copy[i] = c
      out[#out + 1] = copy
    end
  end
  return out
end

return gen
