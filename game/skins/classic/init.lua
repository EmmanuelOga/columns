-- The Classic skin: the look the game always had (the polygon gems drawn into a sprite sheet, the
-- low-resolution animated backgrounds, the retro windows). See game/skins/init.lua for the
-- interface. Its modules share game.skins.classic.env (the layout, the fonts, the settings and the
-- playhead being drawn); every animation is a function of the playhead (game.skins.classic.anim).
local LG = love.graphics
local E = require("game.skins.classic.env")

local rboard    = require("game.skins.classic.gems.board")
local rhud      = require("game.skins.classic.hud.hud").render
local particles = require("game.skins.classic.particles")
local osd       = require("game.skins.classic.osd")
local rscore    = require("game.skins.classic.score")

local skin = { title = "Classic", order = 0 }

function skin.load(ctx)
  E.settings, E.services, E.fonts = ctx.settings, ctx.services, ctx.services.fonts
end

function skin.unload()
  rboard.release()
  particles.release()
end

function skin.resize(L)
  E.setLayout(L)
  rboard.createSheet()
  particles.initialize()
end

function skin.update() end

-- the rewind indicator: a small "<<" and the rate (or ">" and the rate, slow / fast motion)
local function renderIndicator(ind, board)
  local x, y = board.x + board.w, board.y
  local r = math.abs(ind.rate)
  local text = (ind.rewinding and "<< " or "> ") .. (r >= 10 and string.format("%d", r) or string.format("%.1f", r)) .. "x"
  local f = E.fonts.default
  LG.setFont(f)
  LG.setBlendMode("alpha")
  LG.setColor(1, 1, 1, 0.85)
  LG.print(text, x - f:getWidth(text) - 6, y + 4)
end

-- the fade to white
local function renderThunder(alpha, L)
  if not E.settings.thunder then return end
  if alpha > 0 then
    LG.setBlendMode("add")
    LG.setColor(1, 1, 1, alpha)
    LG.rectangle("fill", 0, 0, L.w, L.h)
  end
end

function skin.draw(data, info, L)
  local S = E.settings
  E.T, E.sec = data.T, data.T / 60
  LG.push("all") -- (the state as it was found comes back with the pop)

  E.services.backdrop.draw(data.stripes and "stripes" or info.background)

  local board = L.board
  LG.push()

  if S.shake and (data.shake.x ~= 0 or data.shake.y ~= 0) then
    LG.translate(data.shake.x * L.shake / 2, data.shake.y * L.shake / 2)
  end
  rhud({
    time = data.timer,
    level = info,
    info = data.info.lines,
    light = data.info.light,
    next = data.next,
    stats = data.stats,
    danger = data.danger,
  })
  rboard.render(data, board.x, board.y)

  LG.setBlendMode("add")
  if S.particles then particles.render(data.particles, board.x, board.y) end

  renderThunder(data.thunder, L)

  LG.setBlendMode("add")
  osd.render(data.osd)

  rscore(data.score.shown, L.hud.score.x, L.hud.score.y)
  if data.indicator then renderIndicator(data.indicator, board) end
  LG.pop()
  LG.pop()
end

return skin
