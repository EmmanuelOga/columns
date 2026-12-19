-- tests.support.report: text for people: boards with the piece, events, coverage tables.
--
--   report.state(state)        the board in core.board.format's layout with the piece drawn in
--                              (as "*" over a hole, "#" over a gem) and a line about the piece
--   report.board(state)        the same without the last line (tick, phase, score, piece)
--   report.events(events)      one line per event, cells described
--   report.input(actions)      "left softDrop" ...
--   report.coverage(stats, labels, columns) a table, one row per label

local cell = require("core.cell")
local show = require("tests.support.show")

local report = {}

-- report.state without the line about tick, phase, score and piece
function report.board(state)
  local text = report.state(state)
  return (string.gsub(text, "\n    tick [^\n]*$", ""))
end

function report.state(state)
  if not state then return "(no state)" end
  local map, legend = show.map(state.board)
  local lines = {}
  for line in string.gmatch(map, "[^\n]+") do lines[#lines + 1] = line end
  local p = state.piece
  if p then
    for k = 0, 2 do
      local y = p.y + k
      local line = lines[y]
      if line then
        local pos = 3 + (p.x - 1) * 2
        local over = string.sub(line, pos, pos) ~= "." and "#" or "*"
        lines[y] = string.sub(line, 1, pos - 1) .. over .. string.sub(line, pos + 1)
      end
    end
  end
  local out = {}
  for y, line in ipairs(lines) do out[#out + 1] = string.format("%3d %s", y, line) end
  out[#out + 1] = "    legend " .. legend
  local info = string.format("    tick %d, phase %s, pieces %d, score %d", state.tick, state.phase, state.pieces, state.score.score)
  if p then
    local cells = {}
    for i = 1, 3 do cells[i] = show.cell(p.cells[i]) end
    info = info .. string.format(", piece at (%d, %d): %s", p.x, p.y, table.concat(cells, " / "))
  end
  if state.countdown then info = info .. ", countdown " .. state.countdown end
  out[#out + 1] = info
  return table.concat(out, "\n")
end

local function describeEvent(e)
  local t = e.type
  if t == "moved" then return string.format("moved %+d,%+d (%s)", e.dx, e.dy, e.cause)
  elseif t == "rotated" then return "rotated " .. e.dir
  elseif t == "spawned" then return string.format("spawned at (%d, %d)", e.piece.x, e.piece.y)
  elseif t == "locked" then return string.format("locked at (%d, %d)%s", e.x, e.y, e.hard and " hard" or "")
  elseif t == "over" then return "over (" .. e.reason .. ")"
  elseif t == "fell" then
    local parts = {}
    for _, m in ipairs(e.moves) do parts[#parts + 1] = string.format("(%d: %d->%d)", m.x, m.from, m.to) end
    return "fell round " .. e.round .. ": " .. table.concat(parts, " ")
  elseif t == "cleared" then
    local parts = {}
    for _, c in ipairs(e.result.cleared) do
      parts[#parts + 1] = string.format("(%d,%d) %s %s%s", c.x, c.y, cell.describe(c.before), c.cause,
        c.after ~= cell.HOLE and " stays" or "")
    end
    return string.format("cleared round %d (%d runs, %d burns, %d chains): %s", e.round, #e.result.runs,
      e.result.burns, e.result.chains, table.concat(parts, "; "))
  end
  return t
end

function report.events(events)
  if not events or #events == 0 then return "    (no events)" end
  local out = {}
  for _, e in ipairs(events) do out[#out + 1] = "    " .. describeEvent(e) end
  return table.concat(out, "\n")
end

function report.input(actions)
  local out = {}
  for _, a in ipairs{ "left", "right", "rotateUp", "rotateDown", "softDrop", "hardDrop" } do
    if actions and actions[a] then out[#out + 1] = a end
  end
  return #out > 0 and table.concat(out, " ") or "-"
end

function report.coverage(stats, labels, columns)
  local out = {}
  local head = { string.format("%-10s", "level") }
  for _, c in ipairs(columns) do head[#head + 1] = string.format("%9s", string.sub(c[2], 1, 9)) end
  out[1] = table.concat(head, " ")
  for _, label in ipairs(labels) do
    local row = { string.format("%-10s", tostring(label)) }
    for _, c in ipairs(columns) do row[#row + 1] = string.format("%9d", (stats[label] or {})[c[1]] or 0) end
    out[#out + 1] = table.concat(row, " ")
  end
  return table.concat(out, "\n")
end

return report
