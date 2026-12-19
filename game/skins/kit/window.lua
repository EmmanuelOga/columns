-- game.skins.kit.window: a HUD window: a panel, its border, its title and its content area.
-- LÖVE drawing, no state of its own; every look is in the style.
--
--   window.draw(rect, style, content, ...)
--     rect = { x, y, w, h }; content(w, h, ...) draws the inside, translated to its top left
--     corner (w, h: the room it has)
--     style = {
--       font,                 the title's font (also set for the content)
--       title,                text (nil: no title, the content starts at the padding)
--       fill, border, titleColor = { r, g, b, a }   (border nil: no border)
--       lineWidth (2), lineStyle ("rough"), radius (0: square corners)
--       pad (half a space of the font): the room around the title and the content
--       clip (false): the content is clipped to the window (a scissor, restored after)
--       before(w, h)          optional: drawn after the panel, before the border (a title bar)
--     }
-- Leaves the colour and blend mode it set; the transform and the scissor are restored.

local LG = love.graphics

local window = {}

function window.draw(rect, style, content, ...)
  local font = style.font
  local w, h = rect.w, rect.h
  LG.push()
  LG.translate(rect.x, rect.y)
  LG.setFont(font)
  LG.setLineWidth(style.lineWidth or 2); LG.setLineStyle("smooth")
  LG.setBlendMode("alpha")

  local pad = style.pad or font:getWidth(" ") / 2
  local r = style.radius or 0

  LG.setColor(style.fill)
  if r > 0 then LG.rectangle("fill", 0, 0, w, h, r, r) else LG.rectangle("fill", 0, 0, w, h) end -- base panel

  if style.before then style.before(w, h) end

  if style.border then
    LG.setLineWidth(style.lineWidth or 2); LG.setLineStyle(style.lineStyle or "rough")
    LG.setColor(style.border)
    if r > 0 then LG.rectangle("line", 0, 0, w, h, r, r) else LG.rectangle("line", 0, 0, w, h) end
  end

  local top = pad
  if style.title then
    LG.setColor(style.titleColor or { 1, 1, 1, 1 })
    LG.print(style.title, pad, pad)
    top = pad + font:getHeight(" ")
  end

  if content then
    local cw, ch = w - 2 * pad, h - top - pad - 1
    local sx, sy, sw, sh
    if style.clip then
      sx, sy, sw, sh = LG.getScissor()
      local x0, y0 = LG.transformPoint(pad, top)
      local x1, y1 = LG.transformPoint(pad + cw, top + ch)
      LG.intersectScissor(x0, y0, math.max(0, x1 - x0), math.max(0, y1 - y0))
    end
    LG.translate(pad, top)
    content(cw, ch, ...)
    if style.clip then
      if sx then LG.setScissor(sx, sy, sw, sh) else LG.setScissor() end
    end
  end

  LG.pop()
end

return window
