-- Renders what the terminal front end wrote (a file of escape sequences) as plain text: the
-- screen as it was last shown. Gems are drawn by their colours, so in plain text a blank cell of
-- a gem colour (its body, or the lighter top and darker bottom edges of the larger scales) shows
-- as the colour's letter: Y(ellow) G(reen) C(yan) B(lue) M(agenta) R(ed), a highlighted
-- (clearing) gem as *; a half block whose two halves are of the same gem shows as its letter
-- too, so only the edges of a shape keep their half blocks (▀ ▄).
--   lua tools/ansi2text.lua FILE [COLSxROWS] [MODE]   (default 80x24; truecolor and 256 colours
--   are recognised, MODE 16 for a run with --colors 16)
package.path = "./?.lua;" .. package.path
local vt = require("tests.support.vt")
local screen = require("frontends.tui.screen")
local stamps = require("frontends.tui.stamps")
local ansi = require("frontends.tui.ansi")
local path, size, mode = arg[1], arg[2] or "80x24", arg[3] or "256"
if not path then io.stderr:write("usage: lua tools/ansi2text.lua FILE [COLSxROWS] [truecolor|256|16]\n"); os.exit(2) end
local cols, rows = size:match("^(%d+)x(%d+)$")
cols, rows = tonumber(cols), tonumber(rows)
local f = assert(io.open(path, "rb"))
local v = vt.new(cols, rows)
vt.feed(v, f:read("*a"))
f:close()
-- colour parameters (background "48;...", foreground "38;...") -> letter
local bg, fg = {}, {}
for _, m in ipairs{ mode, "truecolor", "256" } do
  for i, letter in ipairs{ "Y", "G", "C", "B", "M", "R" } do
    local body = screen.gemColor(i)
    local light, dark = stamps.shades(body)
    for _, c in ipairs{ body, light, dark } do
      bg[ansi.color(c, m, true)] = bg[ansi.color(c, m, true)] or letter
      fg[ansi.color(c, m, false)] = fg[ansi.color(c, m, false)] or letter
    end
    local hl = screen.mix(body, 0xffffff, 0.55)
    local hlLight, hlDark = stamps.shades(hl)
    for _, c in ipairs{ hl, hlLight, hlDark } do
      bg[ansi.color(c, m, true)], fg[ansi.color(c, m, false)] = "*", "*"
    end
  end
end
local HALF = { ["▀"] = true, ["▄"] = true }
for y = 1, rows do
  local out = {}
  for x = 1, cols do
    local ch, f1, b1 = vt.at(v, x, y)
    if ch == " " and b1 and bg[b1] then ch = bg[b1]
    elseif HALF[ch] and f1 and b1 and fg[f1] and fg[f1] == bg[b1] then ch = fg[f1] end
    out[x] = ch
  end
  print((table.concat(out):gsub("%s+$", "")))
end
