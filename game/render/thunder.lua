local LG = love.graphics
local K = require('game.constants')

local tweener = require('tweener.base')
local easing = require('tweener.easing')

local sounds = require('game.sounds')

-- the fade to white of the intros and the 'n' key: the tween here (trigger, update, render()).
-- (In a level the skin draws game.frame's thunder.) render(alpha) draws a given alpha.
local thunder = tweener("forward") do
  thunder.add({bright = 0})
  thunder.add({bright = 1}, 0.05, easing.outElastic)
  thunder.add({bright = 0}, 0.25, easing.linear)
  thunder.setCurrent(3)
end

local function render(alpha)
  if not K.THUNDER_ENABLED then return end
  if alpha == nil then
    local b = thunder.getCurrentProperties().bright
    if b > 212 / 255 then -- flicker a little while at the peak.
      alpha = (0.5 + math.random() * (b - 0.5) / 10) / 1.5
    else
      alpha = b / 1.5
    end
  end
  if alpha > 0 then
    LG.setBlendMode("add")
    LG.setColor(1, 1, 1, alpha)
    LG.rectangle("fill", 0, 0, LG.getWidth(), LG.getHeight())
  end
end

return {
  render = render,
  trigger = function(volume) thunder.setCurrent(1); sounds.sfx("thunder", 1, volume or 1) end,
  update = function(dt) thunder.update(dt) end,
}
