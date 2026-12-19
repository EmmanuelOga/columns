-- core.cell: one board cell encoded as a single integer.
--
-- The core (everything under core/) is the deterministic game simulation. It must not
-- require love, game.* or utils.*, must not use math.random, os.time or os.clock, and must
-- run under plain Lua 5.1 as well as LuaJIT (so: no bit library, no ffi, no goto).
--
-- A cell is an integer, so boards can be copied, compared and serialised trivially.
-- The packing is private to this module; the only guarantees are:
--   * cell.HOLE == 0
--   * two cells with the same attributes are the same integer (==)
--   * every function here is pure
--
-- Kinds (cell.kind(c) returns one of these strings):
--   "hole"      empty
--   "normal"    coloured gem; attributes: color 1..6, stays >= 1 (default 1), bomb, pinned, selected
--   "wild"      matches any colour
--   "burn"      gem destroyer, see core.resolve
--   "obstacle"  never matches, falls
--   "wall"      never matches, never falls (always pinned)
--
-- Constructors:
--   cell.HOLE
--   cell.normal{ color = 1..6, stays = n, bomb = "udlr1234" subset, pinned = bool, selected = bool }
--   cell.wild(), cell.burn(), cell.obstacle(), cell.wall()
--
-- Bomb directions (same letters the old game used):
--     1 u 2
--     l   r
--     3 d 4
-- cell.bomb(c) returns the directions in the canonical order "udlr1234" ("" when none), so
-- cell.normal{color=1, bomb="rl"} == cell.normal{color=1, bomb="lr"}.
--
-- Accessors (all total: they accept any cell):
--   cell.kind(c)      -> string
--   cell.color(c)     -> 1..6 for normal gems, 0 otherwise
--   cell.stays(c)     -> n for normal gems, 0 otherwise
--   cell.bomb(c)      -> string
--   cell.pinned(c)    -> true for walls and for normal gems created with pinned = true
--   cell.selected(c)  -> boolean
--   cell.falls(c)     -> true when gravity moves it: not a hole and not pinned
--   cell.matchable(c) -> true for normal and wild
--
-- Derivations (return a new integer):
--   cell.withStays(c, n), cell.withBomb(c, dirs)
--
-- Diagnostics:
--   cell.describe(c)  -> human readable string, e.g. "normal(color=2,stays=2,bomb=lr,pinned,selected)"
--
-- Invalid input (colour out of range, unknown bomb letter, stays < 1 ...) raises an error.
-- As implemented, that includes an unknown key in cell.normal's table, a non-boolean pinned
-- or selected, and withStays / withBomb on anything but a normal gem. describe leaves out
-- stays when it is 1 and bomb when it is "". stays has no upper bound.

local cell = {}

-- Packing: c = kind + 8 * color + 64 * pinned + 128 * selected + 256 * bombMask
--            + 65536 * (stays - 1)
-- kind: 0 hole, 1 normal, 2 wild, 3 burn, 4 obstacle, 5 wall (3 bits); color 0..6 (3 bits);
-- pinned and selected one bit each; bombMask 8 bits, one per letter of "udlr1234";
-- stays - 1 in the remaining high part. Every field is read back with exact integer division
-- (no fractional intermediate values) and %.
local KINDS = { [0] = "hole", "normal", "wild", "burn", "obstacle", "wall" }
local KIND = { hole = 0, normal = 1, wild = 2, burn = 3, obstacle = 4, wall = 5 }
local BOMB_LETTERS = "udlr1234"

local function field(c, base, size)
  return ((c - c % base) / base) % size
end

local function bombMask(dirs)
  if type(dirs) ~= "string" then error("core.cell: bomb must be a string", 3) end
  local mask = 0
  for i = 1, #dirs do
    local pos = string.find(BOMB_LETTERS, string.sub(dirs, i, i), 1, true)
    if not pos then error("core.cell: unknown bomb direction '" .. string.sub(dirs, i, i) .. "'", 3) end
    local bit = 2 ^ (pos - 1)
    if field(mask, bit, 2) == 0 then mask = mask + bit end
  end
  return mask
end

local function isInteger(n)
  return type(n) == "number" and n == math.floor(n)
end

local function flag(v, name)
  if v == nil then return 0 end
  if type(v) ~= "boolean" then error("core.cell: " .. name .. " must be a boolean", 3) end
  return v and 1 or 0
end

local NORMAL_KEYS = { color = true, stays = true, bomb = true, pinned = true, selected = true }

cell.HOLE = 0

function cell.normal(o)
  for k in pairs(o) do
    if not NORMAL_KEYS[k] then error("core.cell: unknown attribute '" .. tostring(k) .. "'", 2) end
  end
  local color, stays = o.color, o.stays or 1
  if not isInteger(color) or color < 1 or color > 6 then
    error("core.cell: color must be an integer in 1..6, got " .. tostring(color), 2)
  end
  if not isInteger(stays) or stays < 1 then
    error("core.cell: stays must be an integer >= 1, got " .. tostring(stays), 2)
  end
  return KIND.normal + 8 * color + 64 * flag(o.pinned, "pinned") + 128 * flag(o.selected, "selected")
    + 256 * bombMask(o.bomb or "") + 65536 * (stays - 1)
end

function cell.wild() return KIND.wild end
function cell.burn() return KIND.burn end
function cell.obstacle() return KIND.obstacle end
function cell.wall() return KIND.wall end

function cell.kind(c)
  return KINDS[c % 8] or "invalid"
end

local function isNormal(c)
  return c % 8 == KIND.normal
end

function cell.color(c)
  return isNormal(c) and field(c, 8, 8) or 0
end

function cell.stays(c)
  return isNormal(c) and (c - c % 65536) / 65536 + 1 or 0
end

function cell.bomb(c)
  if not isNormal(c) then return "" end
  local mask, dirs = field(c, 256, 256), {}
  for i = 1, #BOMB_LETTERS do
    if field(mask, 2 ^ (i - 1), 2) == 1 then dirs[#dirs + 1] = string.sub(BOMB_LETTERS, i, i) end
  end
  return table.concat(dirs)
end

function cell.pinned(c)
  return c % 8 == KIND.wall or (isNormal(c) and field(c, 64, 2) == 1)
end

function cell.selected(c)
  return isNormal(c) and field(c, 128, 2) == 1
end

function cell.falls(c)
  return c ~= cell.HOLE and not cell.pinned(c)
end

function cell.matchable(c)
  local k = c % 8
  return k == KIND.normal or k == KIND.wild
end

local function attributes(c)
  return { color = cell.color(c), stays = cell.stays(c), bomb = cell.bomb(c),
           pinned = cell.pinned(c), selected = cell.selected(c) }
end

function cell.withStays(c, n)
  if not isNormal(c) then error("core.cell: withStays needs a normal gem", 2) end
  local o = attributes(c)
  o.stays = n
  return cell.normal(o)
end

function cell.withBomb(c, dirs)
  if not isNormal(c) then error("core.cell: withBomb needs a normal gem", 2) end
  local o = attributes(c)
  o.bomb = dirs
  return cell.normal(o)
end

function cell.describe(c)
  if not isInteger(c) or c < 0 then return "invalid(" .. tostring(c) .. ")" end
  local kind = cell.kind(c)
  if kind ~= "normal" then return kind end
  local parts = { "color=" .. cell.color(c) }
  if cell.stays(c) > 1 then parts[#parts + 1] = "stays=" .. cell.stays(c) end
  if cell.bomb(c) ~= "" then parts[#parts + 1] = "bomb=" .. cell.bomb(c) end
  if cell.pinned(c) then parts[#parts + 1] = "pinned" end
  if cell.selected(c) then parts[#parts + 1] = "selected" end
  return "normal(" .. table.concat(parts, ",") .. ")"
end

return cell
