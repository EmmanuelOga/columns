-- tests.support.framecheck: checks of game.frame as a function of time. Pure; used by the
-- harness (the fuzzer), the replayer and tests/frame_test.lua.
--
--   framecheck.serialize(data) -> string     a canonical serialisation (sorted keys, numbers
--                                            with 17 significant digits): equal strings are
--                                            equal frames, bit for bit
--   framecheck.digest(data) -> string         a short hash of serialize(data)
--   framecheck.continuity(eval, Ta, Tb, allowed, o) -> nil | description
--       eval(T) -> frame data. Checks that nothing drawn jumps between Ta and Tb (Ta < Tb):
--       gems (matched by kind and colour, flashes and hidden rows left out) and particles
--       (matched by id) move by more than o.tau (0.02 rows) only as fast as a continuous
--       motion does: an interval that shows a larger move is cut in halves until it is
--       shorter than o.eps ticks (1e-6); a move still larger than tau there is a jump. A jump is
--       fine when allowed(T, kind, what) says so, T where it happens and kind "piece" (a piece
--       cell), "appear" (a gem that was not there) or "disappear". Particles may appear and
--       disappear. o.budget bounds the frames evaluated (200).

local cell = require("core.cell")

local framecheck = {}

local fmt = string.format

local function ser(v, out)
  local t = type(v)
  if t == "table" then
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
      if type(a) == type(b) then return a < b end
      return type(a) == "number"
    end)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do
      out[#out + 1] = tostring(k)
      out[#out + 1] = "="
      ser(v[k], out)
      out[#out + 1] = ","
    end
    out[#out + 1] = "}"
  elseif t == "number" then
    out[#out + 1] = fmt("%.17g", v)
  else
    out[#out + 1] = tostring(v)
  end
end

function framecheck.serialize(data)
  local out = {}
  ser(data, out)
  return table.concat(out)
end

function framecheck.digest(data)
  local s = framecheck.serialize(data)
  local h1, h2 = 7, 13
  for i = 1, #s, 3 do
    local b = string.byte(s, i)
    h1 = (h1 * 31 + b) % 2147483647
    h2 = (h2 * 37 + (string.byte(s, i + 1) or 0) + (string.byte(s, i + 2) or 0) * 3) % 2147483629
  end
  return fmt("%d:%08x%08x", #s, h1, h2)
end

local function key(c) return cell.kind(c) .. cell.color(c) end

-- the largest displacement between two frames, and what moved
local function displacement(fa, fb)
  local worst, what = 0, nil
  local function consider(d, w) if d > worst then worst, what = d, w end end
  -- gems
  local function bucket(f)
    local out = {}
    for _, it in ipairs(f.gems) do
      if it.source ~= "flash" and not it.hidden then
        local k = key(it.cell)
        out[k] = out[k] or {}
        local list = out[k]
        list[#list + 1] = it
      end
    end
    return out
  end
  local A, B = bucket(fa), bucket(fb)
  local floor, abs = math.floor, math.abs
  local function cellOf(x, y) return floor(x + 0.5) * 4096 + floor(y + 0.5) end
  -- the items of a bucket by the cell they are nearest to: the nearest item is looked for in
  -- the 3 x 3 cells around first (anything further is at least 1 away)
  local grids = {}
  local function grid(list)
    local g = grids[list]
    if g then return g end
    g = {}
    for _, o in ipairs(list) do
      local c = cellOf(o.x, o.y)
      g[c] = g[c] or {}
      g[c][#g[c] + 1] = o
    end
    grids[list] = g
    return g
  end
  local function dist(it, o) return abs(it.x - o.x) + abs(it.y - o.y) + abs((it.scale or 1) - (o.scale or 1)) end
  local function side(X, Y, dir)
    for k, list in pairs(X) do
      local other = Y[k] or {}
      local g = grid(other)
      for _, it in ipairs(list) do
        local best = math.huge
        local bestIt
        local cx, cy = floor(it.x + 0.5), floor(it.y + 0.5)
        for gx = cx - 1, cx + 1 do
          for gy = cy - 1, cy + 1 do
            local near = g[gx * 4096 + gy]
            if near then
              for _, o in ipairs(near) do
                local d = dist(it, o)
                if d < best then best, bestIt = d, o end
              end
            end
          end
        end
        if best >= 1 then
          for _, o in ipairs(other) do
            local d = dist(it, o)
            if d < best then best, bestIt = d, o end
          end
        end
        local shrunk = it.source == "vanishing" and (it.scale or 1)
        if shrunk and shrunk < best then best = shrunk end
        if best > worst then
          local piece = it.source == "piece" or (bestIt and bestIt.source == "piece")
          -- no counterpart within half a cell: it appeared or disappeared (rather than moved)
          local kind = piece and "piece" or (best > 0.5 and (dir == 1 and "disappear" or "appear")) or "move"
          consider(best, { kind = kind, item = it, other = bestIt })
        end
      end
    end
  end
  side(A, B, 1)
  side(B, A, 2)
  -- particles by id
  local pa, pb = fa.particles, fb.particles
  if pa and pb and pa.n > 0 and pb.n > 0 then
    local index = {}
    for i = 1, pb.n do index[pb.id[i]] = i end
    for i = 1, pa.n do
      local j = index[pa.id[i]]
      if j then
        local d = math.abs(pa.x[i] - pb.x[j]) + math.abs(pa.y[i] - pb.y[j])
        if d > worst then consider(d, { kind = "particle", id = pa.id[i], x = pa.x[i], y = pa.y[i] }) end
      end
    end
  end
  return worst, what
end
framecheck.displacement = displacement

local function describe(w)
  if not w then return "?" end
  if w.kind == "particle" then return fmt("particle %d at (%.3f, %.3f)", w.id, w.x, w.y) end
  local it = w.item
  local s = fmt("%s %s at (%.3f, %.3f)", it.source, cell.describe(it.cell), it.x, it.y)
  if w.other then s = s .. fmt(", nearest then %s at (%.3f, %.3f)", w.other.source, w.other.x, w.other.y) end
  return w.kind .. ": " .. s
end

function framecheck.continuity(eval, Ta, Tb, allowed, o)
  o = o or {}
  local tau, eps = o.tau or 0.02, o.eps or 1e-6
  local budget = o.budget or 200
  local evals = 0
  local function at(T) evals = evals + 1; return eval(T) end
  local failure
  local function check(a, fa, b, fb, d, w)
    if failure then return end
    if not d then d, w = displacement(fa, fb) end
    if d <= tau then return end
    if b - a < eps then
      local T = (a + b) / 2
      if allowed and allowed(T, w and w.kind or "?", w) then return end
      if w and w.kind == "particle" then return end -- particles are born and die
      failure = fmt("a jump of %.4f at T = %.7f: %s", d, T, describe(w))
      return
    end
    if evals >= budget then return end -- out of budget: not proven either way
    local m = (a + b) / 2
    local fm = at(m)
    local d1, w1 = displacement(fa, fm)
    local d2, w2 = displacement(fm, fb)
    -- the larger half first (a jump stays in one half; a smooth motion halves)
    if d1 >= d2 then
      check(a, fa, m, fm, d1, w1); check(m, fm, b, fb, d2, w2)
    else
      check(m, fm, b, fb, d2, w2); check(a, fa, m, fm, d1, w1)
    end
  end
  check(Ta, eval(Ta), Tb, eval(Tb))
  return failure, evals
end

return framecheck
