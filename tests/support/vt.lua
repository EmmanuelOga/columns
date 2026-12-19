-- tests.support.vt: a tiny terminal emulator for what frontends.tui.ansi writes (cursor
-- addressing, clear screen, SGR, the alternate screen), so the terminal front end's output can be
-- read back as text in the tests and by tools/ansi2text.lua.
--
--   local v = vt.new(cols, rows)
--   vt.feed(v, bytes)
--   vt.text(v, o) -> { line, ... }  the alternate screen while it is on, and after it was left
--                                the last alternate screen (what the player saw last); o.bg
--                                (optional): background parameters -> the char a blank cell
--                                with that background shows as
--   vt.at(v, x, y) -> char, fg, bg   the SGR colour parameters ("38;5;196", "48;5;16" ...)

local vt = {}

local function blank(cols, rows)
  local s = { ch = {}, fg = {}, bg = {} }
  for i = 1, cols * rows do s.ch[i] = " " end
  return s
end

function vt.new(cols, rows)
  return { cols = cols, rows = rows, main = blank(cols, rows), alt = nil, last = nil, x = 1, y = 1, fg = nil, bg = nil, rest = "" }
end

local function screen(v) return v.alt or v.main end

local function sgr(v, params)
  if params == "" or params == "0" then v.fg, v.bg = nil, nil; return end
  local list = {}
  for p in params:gmatch("[^;]+") do list[#list + 1] = p end
  local i = 1
  while i <= #list do
    local p = tonumber(list[i])
    if p == 0 then v.fg, v.bg = nil, nil
    elseif p == 38 then
      if list[i + 1] == "5" then v.fg = "38;5;" .. list[i + 2]; i = i + 2
      elseif list[i + 1] == "2" then v.fg = "38;2;" .. list[i + 2] .. ";" .. list[i + 3] .. ";" .. list[i + 4]; i = i + 4 end
    elseif p == 48 then
      if list[i + 1] == "5" then v.bg = "48;5;" .. list[i + 2]; i = i + 2
      elseif list[i + 1] == "2" then v.bg = "48;2;" .. list[i + 2] .. ";" .. list[i + 3] .. ";" .. list[i + 4]; i = i + 4 end
    elseif p and ((p >= 30 and p <= 37) or (p >= 90 and p <= 97)) then v.fg = tostring(p)
    elseif p and ((p >= 40 and p <= 47) or (p >= 100 and p <= 107)) then v.bg = tostring(p)
    end
    i = i + 1
  end
end

function vt.feed(v, bytes)
  local s = v.rest .. bytes
  v.rest = ""
  local i, n = 1, #s
  while i <= n do
    local b = s:byte(i)
    if b == 27 then
      if i == n then v.rest = s:sub(i); return end
      if s:sub(i + 1, i + 1) == "[" then
        local j = i + 2
        while j <= n and not s:sub(j, j):match("[%a~]") do j = j + 1 end
        if j > n then v.rest = s:sub(i); return end
        local params, final = s:sub(i + 2, j - 1), s:sub(j, j)
        if final == "H" then
          local y, x = params:match("^(%d*);?(%d*)$")
          v.y, v.x = tonumber(y) or 1, tonumber(x) or 1
        elseif final == "J" then
          local sc = screen(v)
          for k = 1, v.cols * v.rows do sc.ch[k] = " "; sc.fg[k] = nil; sc.bg[k] = nil end
        elseif final == "m" then
          sgr(v, params)
        elseif final == "h" and params == "?1049" then
          v.alt = blank(v.cols, v.rows)
        elseif final == "l" and params == "?1049" then
          v.last, v.alt = v.alt, nil
        end
        i = j + 1
      else
        i = i + 2
      end
    elseif b == 13 then v.x = 1; i = i + 1
    elseif b == 10 then v.y = math.min(v.rows, v.y + 1); i = i + 1
    elseif b < 32 then i = i + 1
    else
      local c = s:match("^[\194-\244][\128-\191]*", i) or s:sub(i, i)
      if v.x >= 1 and v.x <= v.cols and v.y >= 1 and v.y <= v.rows then
        local sc = screen(v)
        local k = (v.y - 1) * v.cols + v.x
        sc.ch[k], sc.fg[k], sc.bg[k] = c, v.fg, v.bg
      end
      v.x = v.x + 1
      i = i + #c
    end
  end
end

-- o.bg = { [background parameters] = char }: a blank cell with that background shows as char
function vt.text(v, o)
  local sc = v.alt or v.last or v.main
  local bgChars = o and o.bg
  local lines = {}
  for y = 1, v.rows do
    local row = {}
    for x = 1, v.cols do
      local k = (y - 1) * v.cols + x
      local c = sc.ch[k]
      if c == " " and bgChars and sc.bg[k] and bgChars[sc.bg[k]] then c = bgChars[sc.bg[k]] end
      row[x] = c
    end
    lines[y] = (table.concat(row):gsub("%s+$", ""))
  end
  return lines
end

function vt.at(v, x, y)
  local sc = v.alt or v.last or v.main
  local k = (y - 1) * v.cols + x
  return sc.ch[k], sc.fg[k], sc.bg[k]
end

return vt
