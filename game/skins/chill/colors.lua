-- game.skins.chill.colors: Chill's palette. Pure Lua (no love).
--
-- The six gem colours keep the hues of the game's colours (1 yellow, 2 green, 3 cyan, 4 blue,
-- 5 magenta, 6 red) but are tuned for a dark dusk scene and for telling them apart: they differ
-- in lightness as well as hue (L* 87, 58, 87, 36, 64, 37), and their smallest pairwise CIEDE2000
-- difference is 31 for normal vision and about 20 under simulated protanopia, deuteranopia and
-- tritanopia (Machado et al. 2009, full severity). Each also carries a small engraved mark of
-- its own (colors.MARKS), for when colour alone is not enough.

local colors = {}

local function rgb(hex)
  return { tonumber(hex:sub(2, 3), 16) / 255, tonumber(hex:sub(4, 5), 16) / 255, tonumber(hex:sub(6, 7), 16) / 255 }
end

colors.GEMS = {
  rgb("#eadd7b"), -- 1 citrine
  rgb("#2e9f50"), -- 2 jade
  rgb("#98e9e8"), -- 3 sea glass
  rgb("#254ac3"), -- 4 sapphire
  rgb("#dc6fe7"), -- 5 orchid
  rgb("#9a3156"), -- 6 garnet
}
colors.MARKS = { "dot", "triangle", "ring", "diamond", "plus", "bar" }

colors.WILD = rgb("#e9e6f2")     -- a pearl
colors.BURN = rgb("#ff9a4d")     -- an ember's glow
colors.EMBER = rgb("#2a1c22")    -- its stone
colors.SLATE = rgb("#596074")    -- obstacles
colors.WALL = rgb("#1c2036")     -- walls (of the tray's stone)

-- the scene
colors.SKY_TOP = rgb("#121630")
colors.SKY_MID = rgb("#231d3f")
colors.SKY_LOW = rgb("#3a2747")
colors.HORIZON = rgb("#e0a27a")  -- a faint warm glow low on the screen
colors.TRAY = rgb("#0b0e1f")
colors.TEXT = rgb("#ece8f4")
colors.MUTED = rgb("#9c98b8")
colors.ACCENT = rgb("#f2c99a")   -- warm peach: labels, the score rolling
colors.COOL = rgb("#9cc8ff")     -- the rewind
colors.DANGER = rgb("#ff7d8a")   -- a soft rose

-- the colour of a gem's light (glows, motes, the landing guide) for a cell's kind and colour
function colors.light(kind, color)
  if kind == "normal" and colors.GEMS[color] then return colors.GEMS[color] end
  if kind == "burn" then return colors.BURN end
  if kind == "wild" then return colors.WILD end
  return colors.MUTED
end

return colors
