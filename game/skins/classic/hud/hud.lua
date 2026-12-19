local LG = love.graphics
local E = require("game.skins.classic.env")
local anim = require("game.skins.classic.anim")

local renderNext = require('game.skins.classic.hud.next')
local renderStats = require('game.skins.classic.hud.stats')
local renderTimer = require('game.skins.classic.hud.timer')
local renderLevel = require('game.skins.classic.hud.level')
local renderInfo = require('game.skins.classic.hud.info')

local dashedLine = require("utils.love").dashedLine

local function renderAll(data)
  local L, S = E.layout, E.settings
  local BOARD, HUD = L.board, L.hud
  LG.setFont(E.fonts.default)

  local top = E.danger * E.cell

  LG.setBlendMode("alpha")
  LG.setColor(love.math.colorFromBytes(0, 0, 0, 64))
  LG.rectangle("fill", BOARD.x, BOARD.y, BOARD.w, BOARD.h)

  -- 'danger zone'
  LG.setBlendMode("alpha")
  if data.danger then LG.setColor(anim.red(E.sec), 0, 0, 64/255) else LG.setColor(love.math.colorFromBytes(0, 0, 255, 64)) end
  LG.rectangle("fill", BOARD.x + 2, BOARD.y + 2, BOARD.w - 4, top - 4)

  local x1 = BOARD.x + 2
  local x2 = x1 + BOARD.w - 4
  local y = BOARD.y + 2 + top - 4

  LG.setLineWidth(2); LG.setLineStyle("rough")

  LG.setColor(love.math.colorFromBytes(255, 255, 255, 64))
  dashedLine({x1, y, x2, y}, anim.DASH, 12)

  LG.setColor(love.math.colorFromBytes(255, 255, 255, 128))
  LG.rectangle("line", BOARD.x, BOARD.y, BOARD.w, BOARD.h)

  if S.showStats     then renderStats(data.stats, HUD.stats) end
  if S.showNext      then renderNext(data.next, HUD.next) end

  if data.level.timer then
    renderTimer.render(data.time, HUD.timer)
    renderLevel(data.level, HUD.level)
    if S.showInfo then renderInfo.render(data.info, HUD.info, data.light) end
  else
    -- as the timer is not here, we can move things up to fill the space better.
    renderLevel(data.level, HUD.levelNoTimer)
    if S.showInfo then renderInfo.render(data.info, HUD.infoNoTimer, data.light) end
  end

end

return {
  render = renderAll,
}
