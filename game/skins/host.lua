-- game.skins.host: runs the chosen skin for the LÖVE game screen (game/single.lua). LÖVE only.
--
--   host.update(dt, T)        before drawing: makes the skin of the settings (K.SKIN) the active
--                             one if it is not (loading it), then skin.update(dt, T)
--   host.draw(frame, info)    the frame through the active skin, inside push("all") / pop
--   host.enter() / leave()    the game screen is shown / left
--   host.active() -> name     the skin drawing now (nil before the first frame)
--   host.layout() -> layout   the layout the active skin draws on
--   host.note() -> text | nil the note shown on screen after a skin failed (for a few seconds)
--   host.failures() -> n      how many times a skin failed (the smoke test)
--
-- A skin that raises an error in load, resize, update, draw, enter or leave is dropped: the
-- error is printed once on the console, a short note is shown on screen for a few seconds,
-- Classic takes over (the setting too, so it is not tried again until the player picks it), and
-- the frame being drawn is drawn again by Classic. An error in Classic itself is the game's error.
-- See game/skins/init.lua for the skin interface.

local K = require("game.constants")
local LG = love.graphics
local skins = require("game.skins")
local frame = require("game.frame")
local chunky = require("game.render.chunky")

local host = {}

local NOTE_SECONDS = 4

local skin, skinName, ctx, layout
local settings = {}
local note, noteUntil
local failures = 0

local function refreshSettings()
  settings.particles = K.PARTICLES_ENABLED
  settings.shake = K.SHAKE_ENABLED
  settings.thunder = K.THUNDER_ENABLED
  settings.showNext = K.SHOW_NEXT
  settings.showStats = K.SHOW_STATS
  settings.showInfo = K.SHOW_INFO
  settings.backgroundCellSize = K.BACKGROUND_CELL_SIZE
  settings.skin = K.SKIN
end

local fonts = {}
local function refreshFonts()
  fonts.default, fonts.bold, fonts.medium, fonts.small = K.DEFAULT_FONT, K.DEFAULT_FONT_BOLD, K.DEFAULT_MED, K.SMALL_FONT
  fonts.lcd, fonts.osd, fonts.menus, fonts.title, fonts.score = K.LCD_FONT, K.OSD_FONT, K.MENUS_FONT, K.TITLE_FONT, K.SCORE_FONT
end

-- smooth value noise in [0, 1) from frame.hash on the integer lattice
local function noise(x, y, seed)
  local x0, y0 = math.floor(x), math.floor(y)
  local fx, fy = x - x0, y - y0
  fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
  seed = seed or 0
  local h = frame.hash
  local a, b = h(x0, y0, seed), h(x0 + 1, y0, seed)
  local c, d = h(x0, y0 + 1, seed), h(x0 + 1, y0 + 1, seed)
  return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
end

local backdrop = { modes = chunky.modes }
function backdrop.draw(mode)
  if K.BACKGROUND_CELL_SIZE ~= 0 then
    if mode then chunky.setMode(mode) end
    chunky.render()
  else
    LG.setBlendMode("alpha")
    LG.setColor(love.math.colorFromBytes(0, 32, 0))
    LG.rectangle("fill", 0, 0, SCREEN_WIDTH, SCREEN_HEIGHT)
  end
end

local function services(name, dir)
  local s = { fonts = fonts, hash = frame.hash, noise = noise, backdrop = backdrop }
  function s.path(rel) return dir .. "/" .. rel end
  function s.image(rel) return LG.newImage(s.path(rel)) end
  function s.font(rel, size) return LG.newFont(s.path(rel), size) end
  function s.read(rel) return (love.filesystem.read(s.path(rel))) end
  function s.ambient(fn) return fn() end
  function s.log(text) print("skin " .. name .. ": " .. tostring(text)) end
  return s
end

local function layoutFor(sk)
  local base = K.LAYOUT
  if sk.layout then return sk.layout(base) or base end
  return base
end

local function shortError(err)
  local text = tostring(err)
  return (text:gsub("\n.*", ""))
end

local activate -- (name) -> true when it became the active skin

-- the active skin failed: drop it, Classic takes over
local function fail(where, err)
  local name = skinName
  failures = failures + 1
  local message = string.format("Skin '%s' failed in %s: %s", tostring(name), where, tostring(err))
  if name == skins.DEFAULT then error(message, 0) end
  print(message)
  local title = skin and skin.title or name
  note, noteUntil = "Skin " .. tostring(title) .. " failed: back to Classic (" .. shortError(err) .. ")", love.timer.getTime() + NOTE_SECONDS
  if skin then pcall(skin.unload) end
  skin, skinName, ctx = nil, nil, nil
  K.SKIN = skins.DEFAULT
  activate(skins.DEFAULT)
end

function activate(name)
  if name == skinName and skin then return true end
  local sk, err = skins.get(name)
  if not sk then
    -- an unknown or broken skin name (a skin removed since the settings were saved)
    print("Skin '" .. tostring(name) .. "' cannot be used: " .. tostring(err))
    if name == skins.DEFAULT then error("the Classic skin cannot be loaded: " .. tostring(err), 0) end
    if skinName ~= name then note, noteUntil = "Skin " .. tostring(name) .. " is not available: using Classic", love.timer.getTime() + NOTE_SECONDS end
    K.SKIN = skins.DEFAULT
    return activate(skins.DEFAULT)
  end
  if skin then pcall(skin.unload) end
  refreshSettings()
  refreshFonts()
  skin, skinName = sk, name
  layout = layoutFor(sk)
  local dir = skins.DIR .. "/" .. name
  ctx = { name = name, dir = dir, layout = layout, settings = settings, services = services(name, dir) }
  local ok, e = pcall(sk.load, ctx)
  if ok then ok, e = pcall(sk.resize, layout) end
  if not ok then fail("load", e); return false end
  print("Skin: " .. name)
  return true
end

local function ensure()
  local want = K.SKIN or skins.DEFAULT
  if want ~= skinName or not skin then activate(want) end
end

function host.update(dt, T)
  ensure()
  refreshSettings()
  local ok, err = pcall(skin.update, dt, T)
  if not ok then fail("update", err) end
end

local function drawNote()
  if not note then return end
  if love.timer.getTime() > noteUntil then note = nil; return end
  local f = K.DEFAULT_FONT
  -- (wrapped to the screen's width, from the bottom up)
  local maxW = SCREEN_WIDTH - 32
  local textW, lines = f:getWrap(note, maxW)
  local w, h = textW + 16, #lines * f:getHeight() + 8
  local x, y = (SCREEN_WIDTH - w) / 2, SCREEN_HEIGHT - h - f:getHeight()
  LG.setBlendMode("alpha")
  LG.setColor(0, 0, 0, 0.75)
  LG.rectangle("fill", x, y, w, h)
  LG.setColor(1, 0.85, 0.3, 1)
  LG.setFont(f)
  LG.printf(note, x + 8, y + 4, textW, "center")
  LG.setColor(1, 1, 1, 1)
end

function host.draw(data, info)
  ensure()
  refreshSettings()
  refreshFonts()
  local depth = LG.getStackDepth()
  LG.push("all")
  local ok, err = pcall(skin.draw, data, info, layout)
  -- back to the state before the skin, whatever it left (an error may leave pushes and a canvas)
  while LG.getStackDepth() > depth do LG.pop() end
  if not ok then
    fail("draw", err)
    LG.push("all")
    skin.draw(data, info, layout) -- (Classic: its errors are the game's)
    LG.pop()
  end
  drawNote()
end

function host.enter()
  ensure()
  if skin.enter then
    local ok, err = pcall(skin.enter)
    if not ok then fail("enter", err) end
  end
end

function host.leave()
  if skin and skin.leave then
    local ok, err = pcall(skin.leave)
    if not ok then fail("leave", err) end
  end
end

function host.active() return skinName end
function host.layout() return layout end
function host.note() return note end
function host.failures() return failures end

-- a new window size: the layout again, the active skin resizes
require("game.display").onResize(function()
  if not skin then return end
  refreshFonts()
  layout = layoutFor(skin)
  ctx.layout = layout
  local ok, err = pcall(skin.resize, layout)
  if not ok then fail("resize", err) end
end)

return host
