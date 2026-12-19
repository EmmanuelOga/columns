-- the Classic skin's view of the world while it draws, shared by its modules. Set by init.lua:
-- load (settings, services, fonts), resize (the layout and what is computed from it) and draw
-- (the playhead). Nothing else writes it.
local palette = require("game.skins.kit.palette")

local E = {
  layout = nil,      -- game.skins.layout's table
  cell = 0,          -- a gem's side, units (K.GEM_SIZE of old)
  cols = 9, rows = 21, hidden = 0, danger = 3,
  colors = palette.table(), -- { { h, s, l }, ... } (K.GEM_HSL_COLORS of old)
  ncolors = palette.count,
  particleSize = 0,  -- the side of a particle texture, units (K.PARTICLES_BASE_SIZE of old)
  settings = nil,    -- the player's visual settings
  fonts = nil,       -- the game's fonts (services.fonts)
  services = nil,
  T = 0,             -- the playhead of the frame being drawn, ticks
  sec = 0,           -- the same in seconds: the clock of every animation (game.skins.classic.anim)
}

E.NORMAL_GEM_SCALE = 1             -- (the gems once shrank a little to leave space between them)
E.GLITTER_LIGHT_STRENGTH = 128 / 255 -- alpha of the "glitter" of gems
E.PARTICLES_INTENSITY = 0.75

function E.setLayout(L)
  E.layout = L
  E.cell = L.cell
  E.cols, E.rows, E.hidden, E.danger = L.board.cols, L.board.rows, L.board.hidden, L.board.danger
  E.particleSize = 2 ^ math.ceil(math.log(E.cell * 3) / math.log(2))
end

return E
