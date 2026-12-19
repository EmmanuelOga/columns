-- tests.support.drawcheck: what the board renderer draws (game.view.drawList) against the sim
-- state and the animations the events started. Pure; used by the fuzzer and the replayer.
--
--   local d = drawcheck.new(hidden)        hidden: K.HIDDEN_LINES (0)
--   drawcheck.reset(d)                     level start or a rewind: nothing may be animated
--   drawcheck.events(d, events, tick, config)   after each sim.step: the animations the events
--                                          must start (an independent record, not game.anim)
--   drawcheck.check(d, state, items, now) -> nil or a description. items = view.drawList(...)
--                                          for time now (state.tick plus a part of a tick)
--
-- What is checked:
--   * every non-hole board cell below the hidden rows is drawn exactly once, as itself, at its
--     row ("board") or above it while a fall it took part in is still animated ("falling");
--   * a vanishing or flashing gem is drawn exactly for the cells a still-running clear took
--     away (or took a stay from), and a vanishing gem never over a board gem;
--   * when no animation runs the list is exactly the board plus the piece;
--   * the piece: its three cells in order, in its column, within one row below its simulated
--     row, never sliding into the floor or another gem (unless the sim itself overlaps it);
--   * no two drawn gems overlap (same column, less than a row apart).

local cell = require("core.cell")

local drawcheck = {}

local fmt = string.format

function drawcheck.new(hidden)
  return { hidden = hidden or 0, clears = {}, falls = {} }
end

function drawcheck.reset(d)
  d.clears, d.falls = {}, {}
end

function drawcheck.events(d, events, tick, config)
  for _, e in ipairs(events) do
    if e.type == "cleared" then
      d.clears[#d.clears + 1] = { start = tick, duration = config.clearTicks, cells = e.result.cleared }
    elseif e.type == "fell" then
      d.falls[#d.falls + 1] = { start = tick, duration = config.settleTicks, moves = e.moves }
    end
  end
end

local function active(a, now) return now >= a.start and now < a.start + a.duration end

local function where(it) return fmt("%s %s at (%d, %.3f)", it.source, cell.describe(it.cell), it.x, it.y) end

function drawcheck.check(d, state, items, now)
  local b, hidden = state.board, d.hidden
  -- what must be animated now
  local vanish, slides, any = {}, {}, false
  for _, c in ipairs(d.clears) do
    if active(c, now) then
      for _, e in ipairs(c.cells) do vanish[e.x .. ":" .. e.y] = e; any = true end
    end
  end
  for _, f in ipairs(d.falls) do
    if active(f, now) then
      for _, m in ipairs(f.moves) do slides[m.x .. ":" .. m.to] = m; any = true end
    end
  end

  local seen, pieceItems, gems = {}, {}, {}
  for _, it in ipairs(items) do
    local key = it.x .. ":" .. (it.source == "falling" and "" or it.y)
    if it.source == "board" or it.source == "falling" then
      local y = it.row
      if it.source == "falling" then
        local m = slides[it.x .. ":" .. tostring(y)]
        if not m then return "drawn falling gem with no running fall behind it: " .. where(it) end
        if not (it.y >= m.from and it.y <= m.to) then
          return string.format("falling gem drawn at %.3f, outside its fall %d -> %d: %s", it.y, m.from, m.to, where(it))
        end
      elseif y ~= it.y then
        return "board gem drawn off its row " .. tostring(y) .. ": " .. where(it)
      elseif slides[it.x .. ":" .. y] then
        return "a gem that is still falling is drawn at rest: " .. where(it)
      end
      key = it.x .. ":" .. y
      if seen[key] then return "board cell drawn twice: " .. where(it) end
      seen[key] = true
      if y <= hidden or y > b.h then return "gem drawn outside the shown board: " .. where(it) end
      if b[(y - 1) * b.w + it.x] ~= it.cell then
        return fmt("drawn %s where the board has %s at (%d, %d)", where(it), cell.describe(b[(y - 1) * b.w + it.x]), it.x, y)
      end
      gems[#gems + 1] = it
    elseif it.source == "vanishing" or it.source == "flash" then
      if not it.hidden then
        local e = vanish[key]
        if not e then return "drawn " .. where(it) .. " with no running clear of that cell" end
        if e.before ~= it.cell then return "vanishing gem drawn as another cell: " .. where(it) end
        if (it.source == "flash") ~= (e.after ~= cell.HOLE) then return "a cleared cell drawn as " .. where(it) end
        if seen["v" .. key] then return "cleared cell drawn twice: " .. where(it) end
        seen["v" .. key] = true
        if it.source == "vanishing" then
          if not (it.scale >= 0 and it.scale <= 1) then return "vanishing gem scale " .. tostring(it.scale) end
          if b[(it.y - 1) * b.w + it.x] ~= cell.HOLE then return "vanishing gem drawn over a board gem: " .. where(it) end
          gems[#gems + 1] = it
        end
      end
    elseif it.source == "piece" then
      pieceItems[#pieceItems + 1] = it
    else
      return "unknown drawn source " .. tostring(it.source)
    end
  end

  for i = 1, b.w * b.h do
    local y = math.ceil(i / b.w)
    if y > hidden and b[i] ~= cell.HOLE and not seen[(i - (y - 1) * b.w) .. ":" .. y] then
      return fmt("board cell (%d, %d) %s is not drawn", i - (y - 1) * b.w, y, cell.describe(b[i]))
    end
  end
  for key, e in pairs(vanish) do
    if e.y > hidden and not seen["v" .. key] then return fmt("the clear of (%d, %d) is not drawn", e.x, e.y) end
  end

  -- the piece
  local p = state.piece
  if not p then
    if #pieceItems > 0 then return "a piece is drawn while the sim has none" end
  else
    if #pieceItems ~= 3 then return #pieceItems .. " piece cells drawn" end
    local overlaps = false
    for k = 0, 2 do if b[(p.y + k - 1) * b.w + p.x] ~= cell.HOLE then overlaps = true end end
    local y1 = pieceItems[1].y
    for k, it in ipairs(pieceItems) do
      if it.x ~= p.x then return "piece drawn in column " .. it.x .. ", the sim has " .. p.x end
      if it.cell ~= p.cells[k] then return "piece cell " .. k .. " drawn as another cell" end
      if it.y ~= y1 + k - 1 then return "piece cells drawn apart" end
      if (it.blink == true) ~= overlaps then return "piece blinking is " .. tostring(it.blink) .. " but overlapping is " .. tostring(overlaps) end
    end
    if y1 < p.y or y1 >= p.y + 1 then return fmt("piece drawn at row %.3f, the sim has it at %d", y1, p.y) end
    if y1 > p.y and not overlaps then
      local below = p.y + 3
      if below > b.h or b[(below - 1) * b.w + p.x] ~= cell.HOLE then
        return fmt("piece drawn sliding into %s at row %.3f", below > b.h and "the floor" or "a gem", y1)
      end
    end
    if not overlaps then for _, it in ipairs(pieceItems) do gems[#gems + 1] = it end end
  end

  if not any then
    for _, it in ipairs(items) do
      if it.source ~= "board" and it.source ~= "piece" then return "drawn " .. where(it) .. " with no animation running" end
    end
  end

  -- nothing overlaps
  table.sort(gems, function(a, c) if a.x ~= c.x then return a.x < c.x end return a.y < c.y end)
  for i = 2, #gems do
    local a, c = gems[i - 1], gems[i]
    if a.x == c.x and c.y - a.y < 1 - 1e-9 then return "drawn gems overlap: " .. where(a) .. " and " .. where(c) end
  end
  return nil
end

return drawcheck
