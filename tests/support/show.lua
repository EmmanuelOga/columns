-- tests.support.show: values printed as Lua a person can paste into a test.
--
--   show.cell(c)        -> "cell.normal{ color = 2, bomb = \"lr\" }", "cell.wild()", ...
--   show.board(b)       -> 'board.parse([[ ... ]], legend)' source. The rows are in the
--                          format core.board.format produces; cells the built-in characters
--                          cannot express get W (wild), B (burn) or a letter of the legend.
--   show.value(v)       -> a Lua literal for plain data (tables sorted by key)
--   show.mins(m)        -> "{ vert = 3, horz = false, ... }"

local cell  = require("core.cell")

local show = {}

function show.cell(c)
  local kind = cell.kind(c)
  if kind == "hole" then return "cell.HOLE" end
  if kind ~= "normal" then
    if kind == "invalid" then return "--[[invalid]] " .. tostring(c) end
    return "cell." .. kind .. "()"
  end
  local parts = { "color = " .. cell.color(c) }
  if cell.stays(c) > 1 then parts[#parts + 1] = "stays = " .. cell.stays(c) end
  if cell.bomb(c) ~= "" then parts[#parts + 1] = string.format("bomb = %q", cell.bomb(c)) end
  if cell.pinned(c) then parts[#parts + 1] = "pinned = true" end
  if cell.selected(c) then parts[#parts + 1] = "selected = true" end
  return "cell.normal{ " .. table.concat(parts, ", ") .. " }"
end

local BUILTIN = { [cell.HOLE] = ".", [cell.wall()] = "F", [cell.obstacle()] = "O",
                  [cell.wild()] = "W", [cell.burn()] = "B" }
for color = 1, 6 do BUILTIN[cell.normal{ color = color }] = tostring(color) end
local LETTERS = "acdeghijklmnpqrstuvxyzACDEGHIJKLMNPQRSTUVXYZ"

-- the rows and the legend source of a board.
function show.map(b)
  local legend, order, lines = {}, {}, {}
  for y = 1, b.h do
    local row = {}
    for x = 1, b.w do
      local c = b[(y - 1) * b.w + x]
      local ch = BUILTIN[c]
      if not ch then
        ch = legend[c]
        if not ch then
          ch = string.sub(LETTERS, #order + 1, #order + 1)
          if ch == "" then ch = "?" end
          legend[c] = ch
          order[#order + 1] = c
        end
      end
      row[x] = ch
    end
    lines[y] = "| " .. table.concat(row, " ") .. " |"
  end
  local entries = { "W = cell.wild()", "B = cell.burn()" }
  for _, c in ipairs(order) do entries[#entries + 1] = legend[c] .. " = " .. show.cell(c) end
  return table.concat(lines, "\n"), "{ " .. table.concat(entries, ", ") .. " }"
end

function show.board(b)
  local map, legend = show.map(b)
  return "board.parse([[\n" .. map .. "\n]], " .. legend .. ")"
end

function show.mins(m)
  local parts = {}
  for _, d in ipairs{ "vert", "horz", "upDiag", "downDiag" } do
    parts[#parts + 1] = d .. " = " .. tostring(m[d] or false)
  end
  return "{ " .. table.concat(parts, ", ") .. " }"
end

local function key(k)
  if type(k) == "string" and k:match("^[%a_][%w_]*$") then return k end
  return "[" .. (type(k) == "string" and string.format("%q", k) or tostring(k)) .. "]"
end

function show.value(v, indent)
  indent = indent or ""
  if type(v) == "string" then return string.format("%q", v) end
  if type(v) ~= "table" then return tostring(v) end
  local n, keys = #v, {}
  for k in pairs(v) do
    if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) then keys[#keys + 1] = k end
  end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for i = 1, n do parts[#parts + 1] = show.value(v[i], indent .. "  ") end
  for _, k in ipairs(keys) do parts[#parts + 1] = key(k) .. " = " .. show.value(v[k], indent .. "  ") end
  local flat = "{ " .. table.concat(parts, ", ") .. " }"
  if #flat < 100 then return flat end
  return "{\n" .. indent .. "  " .. table.concat(parts, ",\n" .. indent .. "  ") .. "\n" .. indent .. "}"
end

return show
