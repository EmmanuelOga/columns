-- frontends.tui.font: a small built-in font of digits (and the comma) for big numbers in the
-- terminal front end. Each glyph is 3 x 5 dots; with Unicode the dots are drawn two rows to a
-- character with half blocks (3 rows of text), in ASCII one row to a line of "#" (5 rows).
--
--   font.glyph(ch, ascii) -> { row, ... }   the rows of one glyph ("0".."9", ","), nil for others
--   font.width(text) -> columns, font.height(ascii) -> rows
--   font.draw(put, x, y, text, ascii)        put(x, y, row text) for each row of each glyph,
--                                            glyphs a column apart

local font = {}

local DOTS = {
  ["0"] = { "111", "101", "101", "101", "111" },
  ["1"] = { "010", "110", "010", "010", "111" },
  ["2"] = { "111", "001", "111", "100", "111" },
  ["3"] = { "111", "001", "111", "001", "111" },
  ["4"] = { "101", "101", "111", "001", "001" },
  ["5"] = { "111", "100", "111", "001", "111" },
  ["6"] = { "111", "100", "111", "101", "111" },
  ["7"] = { "111", "001", "001", "001", "001" },
  ["8"] = { "111", "101", "111", "101", "111" },
  ["9"] = { "111", "101", "111", "001", "111" },
  [","] = { "0", "0", "0", "1", "1" },
}

local HALF = { ["00"] = " ", ["10"] = "\226\150\128", ["01"] = "\226\150\132", ["11"] = "\226\150\136" } -- ▀ ▄ █

local cache = { [true] = {}, [false] = {} }

function font.glyph(ch, ascii)
  ascii = ascii and true or false
  local hit = cache[ascii][ch]
  if hit then return hit end
  local d = DOTS[ch]
  if not d then return nil end
  local rows = {}
  if ascii then
    for i = 1, 5 do rows[i] = (d[i]:gsub("1", "#"):gsub("0", " ")) end
  else
    for r = 1, 3 do
      local top, bottom = d[2 * r - 1], d[2 * r] or string.rep("0", #d[1])
      local out = {}
      for k = 1, #top do out[k] = HALF[top:sub(k, k) .. bottom:sub(k, k)] end
      rows[r] = table.concat(out)
    end
  end
  cache[ascii][ch] = rows
  return rows
end

function font.height(ascii) return ascii and 5 or 3 end

function font.width(text)
  local w = 0
  for ch in string.gmatch(text, ".") do
    local d = DOTS[ch]
    if d then w = w + #d[1] + 1 end
  end
  return math.max(0, w - 1)
end

function font.draw(put, x, y, text, ascii)
  for ch in string.gmatch(text, ".") do
    local rows = font.glyph(ch, ascii)
    if rows then
      for r, row in ipairs(rows) do put(x, y + r - 1, row) end
      x = x + #DOTS[ch][1] + 1
    end
  end
end

return font
