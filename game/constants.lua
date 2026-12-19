local mathx = require 'utils.mathx'
local view = require 'game.view'
local layout = require 'game.skins.layout'
local palette = require 'game.skins.kit.palette'

local K = {}
local LG = love.graphics
local loader = require 'utils.loader'

-- only some keys are storables, namely the ones that are not user data or
-- affected by the screen height and width.
local STORABLES = {
  "KEYS_SINGLE", "SFX_VOLUME", "BGM_VOLUME", "MASTER_VOLUME",
  "PARTICLES_ENABLED", "SHAKE_ENABLED", "THUNDER_ENABLED", "SHOW_NEXT", "SHOW_STATS", "SHOW_INFO",
  "SHOW_FPS", "BACKGROUND_CELL_SIZE"
}

K.store = function()
  local settings = {}
  for _, v in ipairs(STORABLES) do settings[v] = K[v] end
  if loader.saveTable("settings.dat", settings) then print("Saved settings.") end
end

-- puts saved settings over the current (default) ones. A table setting is merged key by
-- key, so an entry added after the settings were saved (e.g. KEYS_SINGLE.REWIND or MARK) keeps its
-- default.
K.applySettings = function(settings)
  for _, v in ipairs(STORABLES) do
    local saved = settings[v]
    if type(saved) == "table" and type(K[v]) == "table" then
      local merged = {}
      for key, value in pairs(K[v]) do merged[key] = value end
      for key, value in pairs(saved) do merged[key] = value end
      K[v] = merged
    elseif type(saved) ~= "nil" then
      K[v] = saved
    end
  end
end

K.restore = function()
  local settings = loader.loadTable('settings.dat')

  if not settings then
    print("Could not load non-screen user settings.")
  else
    K.applySettings(settings)
    print("Restored previous non-screen settings.")
  end

  -- only this one needs to be applied right away.
  love.audio.setVolume(K.MASTER_VOLUME)
end

-- the user settings (the STORABLES) at their default values. Called once, when this module
-- loads; K.restore() then puts the saved ones over them.
K.defaults = function()
  K.SHAKE_ENABLED = true
  K.PARTICLES_ENABLED = true
  K.SHOW_FPS = false
  K.BACKGROUND_CELL_SIZE = 2 -- 0.5 to 10
  K.THUNDER_ENABLED = true

  K.SHOW_INFO = true
  K.SHOW_STATS = false
  K.SHOW_NEXT = true

  K.MASTER_VOLUME = 1
  K.SFX_VOLUME = 0.4
  K.BGM_VOLUME = 0.15

  love.audio.setVolume(K.MASTER_VOLUME)

  K.KEYS_SINGLE = {
    RUP    = "up",
    DOWN   = "down",
    LEFT  = "left",
    RIGHT = "right",
    DROP  = "space",
    RDOWN  = "lctrl",
    REWIND = "backspace",
    MARK   = "f2", -- "that looked wrong": marks the tick in the game's recording
  }
end

-- calculates the layout constants from SCREEN_WIDTH and SCREEN_HEIGHT (and the fonts, which
-- are sized from them). Called again whenever the window changes size (game.display); it
-- leaves the user settings alone.
K.update = function()
  local w, h = SCREEN_WIDTH, SCREEN_HEIGHT

  -- the layout of the game screen (game.skins.layout: the skins get the same table)
  local L = layout.compute(w, h, LG.getDPIScale and LG.getDPIScale() or 1)
  K.LAYOUT = L

  -- one color for each of our gems (h, s, l in 0 .. 1)
  K.GEM_HSL_COLORS = palette.table()
  K.NUM_GEMS = #K.GEM_HSL_COLORS

  -- board logical size
  K.BOARD_WIDTH = L.board.cols
  K.BOARD_HEIGHT = L.board.rows
  K.HIDDEN_LINES = L.board.hidden
  K.COLUMN_HEIGHT = L.board.danger
  K.VISIBLE_BOARD_HEIGHT = K.BOARD_HEIGHT - K.HIDDEN_LINES
  K.BOARD_SHAKE_OFFSET = L.shake -- set to 0 to disable

  -- fall, lock and clear timings are core.sim's (sim.defaults, in ticks).

  -- playfields sizes
  K.WIDTH_BORDER = L.playfield.border
  K.PFW = L.playfield.w -- playfield width
  K.PFH = L.playfield.h -- playfield height, golden ratio.
  K.HEIGHT_BORDER = L.playfield.top

  -- board and gems sizes. Gems are always square
  K.GEM_SIZE = L.cell
  K.BOARD_SCREEN_WIDTH = L.board.w
  K.BOARD_SCREEN_HEIGHT = L.board.h

  K.NORMAL_GEM_SCALE = 1     -- shrink a little the gems so there is space between them.
  K.GLITTER_LIGHT_STRENGTH = 128 / 255 -- alpha of the "glitter" of gems.

  K.NUM_MESSAGES = 7

  ----------------------------------------------------------------------------

  K.SINGLE = {  -- placement of stuff for single player mode (game.skins.layout's rectangles).
    SCORE = L.hud.score, NEXT = L.hud.next, STATS = L.hud.stats, TIMER = L.hud.timer,
    LEVEL = L.hud.level, INFO = L.hud.info, LEVEL_NO_TIMER = L.hud.levelNoTimer,
    INFO_NO_TIMER = L.hud.infoNoTimer, BOARD = L.board,
  }

  K.TIMER = { SEGMENTS = view.TIMER.SEGMENTS, MAX_TIME = view.TIMER.MAX_TIME }
  K.TIMER.TOTAL_SEGEMENTS = K.TIMER.SEGMENTS[1] + K.TIMER.SEGMENTS[2] + K.TIMER.SEGMENTS[3]

  K.PARTICLES_BASE_SIZE = 2 ^ math.ceil(mathx.log2(K.GEM_SIZE * 3))
  K.PARTICLES_INTENSITY = 0.75

  -- fonts
  K.TITLE_FONT   = LG.newFont('media/fonts/virgo.ttf', math.min(w, h) / 4)
  K.SCORE_FONT   = LG.newFont('media/fonts/virgo.ttf', math.min(w, h) / 8)
  K.LCD_FONT     = LG.newFont('media/fonts/virgo.ttf', math.min(w, h) / 16)
  K.SMALL_FONT   = LG.newFont('media/fonts/virgo.ttf', math.min(w, h) / 36)

  K.MENUS_FONT   = LG.newFont('media/fonts/slkscrb.ttf', math.min(w, h) / 16)

  K.OSD_FONT     = LG.newFont('media/fonts/slkscr.ttf', math.min(w, h) / 8)
  K.DEFAULT_FONT = LG.newFont('media/fonts/slkscr.ttf', math.min(w, h) / 35)
  K.DEFAULT_MED  = LG.newFont('media/fonts/slkscr.ttf', math.min(w, h) / 32)

  K.DEFAULT_FONT_BOLD = LG.newFont('media/fonts/slkscreb.ttf', math.min(w, h) / 35)

  K.INTRO_FONT   = LG.newFont('media/fonts/nevis.ttf', math.min(w, h) / 16)
  K.CREDITS_FONT = LG.newFont('media/fonts/nevis.ttf', math.min(w, h) / 16)

  K.TITLE_X0 = (w - K.TITLE_FONT:getWidth("COLUMNS!")) / 2
  K.TITLE_Y0 = (0 + K.TITLE_FONT:getHeight("X") / 6)

  K.TITLE_SHADOW_X0 = K.TITLE_X0 + K.TITLE_FONT:getWidth("X") / 15
  K.TITLE_SHADOW_Y0 = K.TITLE_Y0 + K.TITLE_FONT:getHeight("X") / 20

  K.MENUS_X0 = K.TITLE_X0 + math.min(w, h) / 8
  K.MENUS_Y0 = h - K.MENUS_FONT:getHeight("COLUMNS!") * 1.1 * 8.5
  -- y of a menu screen's title. Menus used to pass K.MENUS_X0 here, which is
  -- 118 px at 800x600; keep that position and scale it with the height.
  K.MENUS_TITLE_Y0 = h * 118 / 600
  K.MAX_MENU_ITEMS = 7

  K.MENU_SELECTED_OFFSET = math.min(w, h) / 32
  K.MENU_UNSELECTED_FG = {1, 1, 1, 212 / 255}
  K.MENU_SELECTED_FG_HSL = {0, 1, 0.6}

  -- if called multiple times this method can generate quite some garbage.
  collectgarbage("collect")

  return K
end

K.defaults()
return K.update()
