-- tests.support.skincheck: runs one skin against the recording fake of love.graphics
-- (tests.support.fakelove) and checks what it draws (the rules of game/skins/init.lua). Pure Lua.
--
--   local run = skincheck.new(F, name, o)   F: the installed fake; o.settings overrides
--   run:load(layout)                        skins.get, load, resize (errors are raised)
--   run:resize(layout)
--   run:frame(data, info) -> nil | problem  update, draw, update, draw again: no error, no NaN,
--                                           the state left as found, every shown gem drawn near
--                                           its place, the same calls both times
--   run:unload()
--   skincheck.layouts                       the layouts every skin is drawn on
--   skincheck.gemCenter(L, g) -> x, y       where a gem of the frame is centred on screen

local skins     = require("game.skins")
local layoutM   = require("game.skins.layout")
local frame     = require("game.frame")

local skincheck = {}
skincheck.__index = skincheck

local fmt = string.format

-- w, h, dpi: the usual window on a plain and a Retina display, a very wide and short one, a small
-- one, a big one
skincheck.layouts = {
  { 800, 600, 1 }, { 800, 600, 2 }, { 1600, 450, 2 }, { 480, 360, 1 }, { 2560, 1440, 1 },
}

local BACKDROP_MODES = { "checkers", "drops", "fire", "interference", "stripes" }

local function fonts(G, L)
  local m = math.min(L.w, L.h)
  return {
    default = G.newFont(m / 35), bold = G.newFont(m / 35), medium = G.newFont(m / 32), small = G.newFont(m / 36),
    lcd = G.newFont(m / 16), osd = G.newFont(m / 8), menus = G.newFont(m / 16), title = G.newFont(m / 4),
    score = G.newFont(m / 8),
  }
end

function skincheck.new(F, name, o)
  o = o or {}
  local self = setmetatable({ F = F, name = name }, skincheck)
  local settings = { particles = true, shake = true, thunder = true, showNext = true, showStats = true, showInfo = true,
                     backgroundCellSize = 2, skin = name }
  for k, v in pairs(o.settings or {}) do settings[k] = v end
  self.settings = settings
  return self
end

function skincheck:services(L)
  local G = love.graphics
  local dir = skins.DIR .. "/" .. self.name
  local valid = {}
  for _, m in ipairs(BACKDROP_MODES) do valid[m] = true end
  local s = { fonts = fonts(G, L), hash = frame.hash, backdrop = { modes = BACKDROP_MODES } }
  function s.backdrop.draw(mode)
    if mode ~= nil and not valid[mode] then error("backdrop.draw: no backdrop mode " .. tostring(mode), 2) end
    G.setBlendMode("alpha")
    G.setColor(1, 1, 1, 1)
    G.rectangle("fill", 0, 0, L.w, L.h)
  end
  function s.noise(x, y, seed) return (frame.hash(math.floor(x * 7), math.floor(y * 7), seed or 0)) end
  function s.path(rel) return dir .. "/" .. rel end
  function s.image(rel) return G.newImage(s.path(rel)) end
  function s.font(rel, size) return G.newFont(s.path(rel), size) end
  function s.read(rel) local f = io.open(s.path(rel), "rb"); if not f then return nil end local t = f:read("*a"); f:close(); return t end
  s.ambient = self.F.ambient
  function s.log() end
  return s
end

function skincheck:load(spec)
  local F = self.F
  F.setScreen(spec[1], spec[2], spec[3])
  F.reset()
  local base = layoutM.compute(spec[1], spec[2], spec[3])
  local skin = assert(skins.get(self.name))
  self.skin = skin
  local L = skin.layout and skin.layout(base) or base
  self.layout = L
  self.svc = self:services(L)
  skin.load({ name = self.name, dir = skins.DIR .. "/" .. self.name, layout = L, settings = self.settings, services = self.svc })
  skin.resize(L)
  return L
end

function skincheck:unload() self.skin.unload() end

function skincheck.gemCenter(L, g)
  local b = L.board
  return b.x + (g.x - 0.5) * L.cell, b.y + (g.y - 0.5 - b.hidden) * L.cell
end

-- the gems that must be seen: shown (not hidden, a blinking piece only when on), not a flash
-- (drawn over its board gem), not a cleared gem shrunk almost to nothing
local function shown(g)
  if g.hidden then return false end
  if g.source == "flash" then return false end
  if g.source == "piece" and g.blink and not g.blinkOn then return false end
  if g.source == "vanishing" and (g.scale or 1) < 0.05 then return false end
  return true
end

local function covered(F, L, data, settings)
  local cell = L.cell
  local shake = 0
  if settings.shake then shake = math.max(math.abs(data.shake.x), math.abs(data.shake.y)) * L.shake / 2 end
  local tol = 0.35 * cell + shake
  local maxSize = 2.5 * cell
  local draws = {}
  for _, d in ipairs(F.draws) do
    if d.screenSized and d.x1 - d.x0 <= maxSize and d.y1 - d.y0 <= maxSize then draws[#draws + 1] = d end
  end
  for _, g in ipairs(data.gems) do
    if shown(g) then
      local cx, cy = skincheck.gemCenter(L, g)
      local found = false
      for _, d in ipairs(draws) do
        local dx, dy = (d.x0 + d.x1) / 2, (d.y0 + d.y1) / 2
        if math.abs(dx - cx) <= tol and math.abs(dy - cy) <= tol then found = true; break end
      end
      if not found then
        return fmt("nothing drawn near the %s gem %s at column %.3f row %.3f (screen %.1f, %.1f)",
          g.source, require("core.cell").describe(g.cell), g.x, g.y, cx, cy)
      end
    end
  end
  return nil
end

local function stateProblem(before, after)
  if after.depth ~= before.depth then return fmt("the transform stack is %d deep after draw, %d before (push without pop?)", after.depth, before.depth) end
  if after.canvas then return "a canvas is still set after draw: " .. after.canvas end
  if after.shader then return "a shader is still set after draw: " .. after.shader end
  if after.scissor then return "a scissor is still set after draw: " .. after.scissor end
  if after.stencil then return "the stencil test is still on after draw" end
  local c = after.color
  if c[1] ~= 1 or c[2] ~= 1 or c[3] ~= 1 or c[4] ~= 1 then return fmt("the colour after draw is %.3f, %.3f, %.3f, %.3f, not white", c[1], c[2], c[3], c[4]) end
  if after.blend ~= "alpha" or after.alphaMode ~= "alphamultiply" then return "the blend mode after draw is " .. tostring(after.blend) .. " " .. tostring(after.alphaMode) end
  if after.lineWidth ~= before.lineWidth then return "the line width after draw is " .. tostring(after.lineWidth) end
  if after.lineStyle ~= before.lineStyle then return "the line style after draw is " .. tostring(after.lineStyle) end
  if after.font ~= before.font then return "the font after draw is not the one before" end
  return nil
end

function skincheck:drawOnce(data, info)
  local F, skin, L = self.F, self.skin, self.layout
  F.reset()
  F.clear()
  local before = F.state()
  local ok, err = pcall(skin.draw, data, info, L)
  if not ok then return nil, "error in draw: " .. tostring(err) end
  if #F.problems > 0 then return nil, "bad calls in draw: " .. F.problems[1] end
  local p = stateProblem(before, F.state())
  if p then return nil, p end
  return F.log
end

function skincheck:frame(data, info)
  local skin = self.skin
  local ok, err = pcall(skin.update, 1 / 60, data.T)
  if not ok then return "error in update: " .. tostring(err) end
  local log1, p = self:drawOnce(data, info)
  if not log1 then return p end
  p = covered(self.F, self.layout, data, self.settings)
  if p then return p end
  ok, err = pcall(skin.update, 1 / 60, data.T)
  if not ok then return "error in update: " .. tostring(err) end
  local log2
  log2, p = self:drawOnce(data, info)
  if not log2 then return p end
  for i = 1, math.max(#log1, #log2) do
    if log1[i] ~= log2[i] then
      return fmt("the same frame drawn twice differs at call %d: %s, then %s (a clock or state of its own?)",
        i, tostring(log1[i]), tostring(log2[i]))
    end
  end
  return nil
end

return skincheck
