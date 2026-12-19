-- tests.support.fakelove: a recording fake of love.graphics (and the bits of love.math, love.image
-- and love.timer a skin uses), for testing skins headless (tests/skins/skins_test.lua). Pure Lua.
--
--   local F = fakelove.install(o)   fills the global love's tables in place (modules that cached
--                                   love.graphics see the fake) and returns the fake (the same one
--                                   when called again). o = { w, h, dpi }; F.setScreen(w, h, dpi)
--                                   changes them.
--   F.log                           every call since F.clear(), one string each: the name and its
--                                   arguments (numbers rounded to 5 significant digits, objects by
--                                   their id), batch adds and canvas switches included
--   F.draws                         what was drawn since F.clear(): { op, target ("screen" or a
--                                   canvas id), screenSized (a canvas the size of the screen),
--                                   x0, y0, x1, y1 (the bounding box in the target's units) }; a
--                                   sprite batch adds one record per sprite
--   F.clear()                       forgets the log and the draws
--   F.state() -> { depth, canvas, shader, scissor, color = { r, g, b, a }, blend, alphaMode,
--                  lineWidth, lineStyle, font, stencil }
--   F.reset()                       the state at the start of a frame: no transform, no canvas,
--                                   no shader, no scissor, white, "alpha", line width 1,
--                                   "smooth", the default font
--   F.problems                      calls with a NaN or an infinite number, pops of an empty
--                                   stack ... (strings)
--   F.ambient(fn)                   runs fn with the log replaced by one "ambient" line
--   F.clock(on)                     love.timer.getTime and math.random move on every call
--                                   (default on): a draw that reads them is not repeatable

local fakelove = {}

local fmt, floor = string.format, math.floor

local function finite(v) return v == v and v ~= math.huge and v ~= -math.huge end

function fakelove.install(o)
  o = o or {}
  if fakelove.installed then -- (one fake per process: modules keep the functions they saw)
    local F = fakelove.installed
    F.setScreen(o.w or F.w, o.h or F.h, o.dpi or F.dpi)
    return F
  end
  local F = { w = o.w or 800, h = o.h or 600, dpi = o.dpi or 1, log = {}, draws = {}, problems = {} }
  local nextId = 0
  local function newObject(kind, t)
    nextId = nextId + 1
    t = t or {}
    t.__kind, t.__id = kind, kind .. "#" .. nextId
    return t
  end

  -- the state
  local S
  local function matrixIdentity() return { 1, 0, 0, 1, 0, 0 } end -- a, b, c, d, e, f
  function F.reset()
    S = { m = matrixIdentity(), stack = {}, canvas = nil, shader = nil, scissor = nil,
          color = { 1, 1, 1, 1 }, blend = "alpha", alphaMode = "alphamultiply", lineWidth = 1,
          lineStyle = "smooth", font = F.defaultFont, stencil = nil, pointSize = 1 }
  end
  function F.state()
    return { depth = #S.stack, canvas = S.canvas and S.canvas.__id, shader = S.shader and S.shader.__id,
             scissor = S.scissor and table.concat(S.scissor, ","), color = { S.color[1], S.color[2], S.color[3], S.color[4] },
             blend = S.blend, alphaMode = S.alphaMode, lineWidth = S.lineWidth, lineStyle = S.lineStyle,
             font = S.font, stencil = S.stencil }
  end

  local ambientDepth = 0
  local function show(v)
    local t = type(v)
    if t == "number" then
      if not finite(v) then return "NaN!" end
      return fmt("%.5g", v)
    elseif t == "table" then
      if v.__id then return v.__id end
      local parts = {}
      for i = 1, #v do parts[i] = show(v[i]) end
      return "{" .. table.concat(parts, ",") .. "}"
    elseif t == "function" then return "fn"
    end
    return tostring(v)
  end
  local function record(name, ...)
    local n = select("#", ...)
    local args = { ... }
    for i = 1, n do
      local v = args[i]
      if type(v) == "number" and not finite(v) then F.problems[#F.problems + 1] = name .. ": argument " .. i .. " is " .. tostring(v) end
      if type(v) == "table" and not v.__id then
        for j = 1, #v do
          if type(v[j]) == "number" and not finite(v[j]) then F.problems[#F.problems + 1] = name .. ": a table argument holds " .. tostring(v[j]) end
        end
      end
    end
    if ambientDepth > 0 then return end
    local parts = {}
    for i = 1, n do parts[i] = show(args[i]) end
    F.log[#F.log + 1] = name .. "(" .. table.concat(parts, ",") .. ")"
  end

  function F.clear() F.log, F.draws, F.problems = {}, {}, {} end
  function F.ambient(fn)
    record("ambient")
    ambientDepth = ambientDepth + 1
    local ok, err = pcall(fn)
    ambientDepth = ambientDepth - 1
    if not ok then error(err, 0) end
  end

  -- transforms
  local function apply(m, x, y) return m[1] * x + m[3] * y + m[5], m[2] * x + m[4] * y + m[6] end
  local function mul(m, n) -- m * n
    return { m[1] * n[1] + m[3] * n[2], m[2] * n[1] + m[4] * n[2], m[1] * n[3] + m[3] * n[4], m[2] * n[3] + m[4] * n[4],
             m[1] * n[5] + m[3] * n[6] + m[5], m[2] * n[5] + m[4] * n[6] + m[6] }
  end
  local function translateM(x, y) return { 1, 0, 0, 1, x or 0, y or 0 } end
  local function scaleM(sx, sy) sx = sx or 1; return { sx, 0, 0, sy or sx, 0, 0 } end
  local function rotateM(r) local c, s = math.cos(r or 0), math.sin(r or 0); return { c, s, -s, c, 0, 0 } end
  local function shearM(kx, ky) return { 1, ky or 0, kx or 0, 1, 0, 0 } end
  local function drawM(x, y, r, sx, sy, ox, oy, kx, ky)
    local m = translateM(x, y)
    m = mul(m, rotateM(r))
    m = mul(m, scaleM(sx or 1, sy or sx or 1))
    m = mul(m, shearM(kx, ky))
    return mul(m, translateM(-(ox or 0), -(oy or 0)))
  end

  local function target() return S.canvas and S.canvas.__id or "screen" end
  local function screenSized()
    return S.canvas == nil or (S.canvas.w == F.w and S.canvas.h == F.h)
  end
  -- a drawn box: corners of the local rectangle x0..x1, y0..y1 under m (default: the current)
  local function box(op, x0, y0, x1, y1, m)
    m = m or S.m
    local ax, ay = apply(m, x0, y0)
    local bx, by = apply(m, x1, y0)
    local cx, cy = apply(m, x0, y1)
    local dx, dy = apply(m, x1, y1)
    F.draws[#F.draws + 1] = { op = op, target = target(), screenSized = screenSized(),
      x0 = math.min(ax, bx, cx, dx), y0 = math.min(ay, by, cy, dy), x1 = math.max(ax, bx, cx, dx), y1 = math.max(ay, by, cy, dy) }
  end
  local function points(op, list)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for i = 1, #list - 1, 2 do
      local x, y = list[i], list[i + 1]
      if x < x0 then x0 = x end; if x > x1 then x1 = x end
      if y < y0 then y0 = y end; if y > y1 then y1 = y end
    end
    if x0 <= x1 then box(op, x0, y0, x1, y1) end
  end
  local function flat(...)
    local a = ...
    if type(a) == "table" then return a end
    return { ... }
  end

  -- fonts
  local function newFont(a, b)
    local size = type(a) == "number" and a or b or 12
    local f = newObject("Font", { size = size })
    function f.getWidth(_, text) return #tostring(text) * size * 0.6 end
    function f.getHeight() return size end
    function f.getLineHeight() return 1 end
    function f.getAscent() return size * 0.8 end
    function f.getDescent() return -size * 0.2 end
    function f.getBaseline() return size * 0.8 end
    function f.setFilter() end
    function f.hasGlyphs() return true end
    function f.setLineHeight() end
    function f.getWrap(_, text, limit)
      local lines, line, widest = {}, "", 0
      for word in tostring(text):gmatch("%S+") do
        local try = line == "" and word or line .. " " .. word
        if #try * size * 0.6 > limit and line ~= "" then
          lines[#lines + 1] = line; widest = math.max(widest, #line * size * 0.6); line = word
        else line = try end
      end
      if line ~= "" then lines[#lines + 1] = line; widest = math.max(widest, #line * size * 0.6) end
      return widest, lines
    end
    return f
  end
  F.defaultFont = newFont(12)

  local function texture(kind, w, h)
    local t = newObject(kind, { w = w, h = h })
    function t.getWidth() return t.w end
    function t.getHeight() return t.h end
    function t.getDimensions() return t.w, t.h end
    function t.getPixelWidth() return t.w * F.dpi end
    function t.getPixelHeight() return t.h * F.dpi end
    function t.getPixelDimensions() return t.w * F.dpi, t.h * F.dpi end
    function t.getDPIScale() return F.dpi end
    function t.setFilter(_, ...) record(t.__id .. ":setFilter", ...) end
    function t.getFilter() return "linear", "linear" end
    function t.setMipmapFilter(_, ...) record(t.__id .. ":setMipmapFilter", ...) end
    function t.getMipmapFilter() return nil end
    function t.setWrap(_, ...) record(t.__id .. ":setWrap", ...) end
    function t.release() t.released = true; return true end
    function t.replacePixels() record(t.__id .. ":replacePixels") end
    function t.type() return kind end
    function t.typeOf(_, k) return k == kind or k == "Texture" or k == "Drawable" or k == "Object" end
    return t
  end

  local G = love.graphics
  -- the state functions
  function G.getDimensions() return F.w, F.h end
  function G.getWidth() return F.w end
  function G.getHeight() return F.h end
  function G.getDPIScale() return F.dpi end
  function G.getPixelDimensions() return F.w * F.dpi, F.h * F.dpi end
  function G.getPixelWidth() return F.w * F.dpi end
  function G.getPixelHeight() return F.h * F.dpi end
  function G.isActive() return true end
  function G.getStackDepth() return #S.stack end

  function G.push(kind)
    record("push", kind)
    if #S.stack >= 64 then error("Maximum stack depth reached (more pushes than pops?)", 2) end
    local saved = { kind = kind or "transform", m = { unpack(S.m) } }
    if kind == "all" then
      saved.canvas, saved.shader, saved.scissor, saved.color = S.canvas, S.shader, S.scissor, { unpack(S.color) }
      saved.blend, saved.alphaMode, saved.lineWidth, saved.lineStyle, saved.font = S.blend, S.alphaMode, S.lineWidth, S.lineStyle, S.font
      saved.stencil, saved.pointSize = S.stencil, S.pointSize
    end
    S.stack[#S.stack + 1] = saved
  end
  function G.pop()
    record("pop")
    local saved = S.stack[#S.stack]
    if not saved then error("Minimum stack depth reached (more pops than pushes?)", 2) end
    S.stack[#S.stack] = nil
    S.m = saved.m
    if saved.kind == "all" then
      S.canvas, S.shader, S.scissor, S.color = saved.canvas, saved.shader, saved.scissor, saved.color
      S.blend, S.alphaMode, S.lineWidth, S.lineStyle, S.font = saved.blend, saved.alphaMode, saved.lineWidth, saved.lineStyle, saved.font
      S.stencil, S.pointSize = saved.stencil, saved.pointSize
    end
  end
  function G.origin() record("origin"); S.m = matrixIdentity() end
  function G.translate(x, y) record("translate", x, y); S.m = mul(S.m, translateM(x, y)) end
  function G.scale(sx, sy) record("scale", sx, sy); S.m = mul(S.m, scaleM(sx, sy)) end
  function G.rotate(r) record("rotate", r); S.m = mul(S.m, rotateM(r)) end
  function G.shear(kx, ky) record("shear", kx, ky); S.m = mul(S.m, shearM(kx, ky)) end
  function G.transformPoint(x, y) return apply(S.m, x, y) end
  function G.inverseTransformPoint(x, y)
    local m = S.m
    local det = m[1] * m[4] - m[2] * m[3]
    local px, py = x - m[5], y - m[6]
    return (m[4] * px - m[3] * py) / det, (-m[2] * px + m[1] * py) / det
  end

  function G.setColor(r, g, b, a)
    if type(r) == "table" then r, g, b, a = r[1], r[2], r[3], r[4] end
    record("setColor", r, g, b, a)
    S.color = { r or 1, g or 1, b or 1, a or 1 }
  end
  function G.getColor() return S.color[1], S.color[2], S.color[3], S.color[4] end
  function G.setBackgroundColor(...) record("setBackgroundColor", ...) end
  function G.setBlendMode(mode, alphaMode)
    record("setBlendMode", mode, alphaMode)
    S.blend, S.alphaMode = mode, alphaMode or "alphamultiply"
  end
  function G.getBlendMode() return S.blend, S.alphaMode end
  function G.setLineWidth(w) record("setLineWidth", w); S.lineWidth = w end
  function G.getLineWidth() return S.lineWidth end
  function G.setLineStyle(s) record("setLineStyle", s); S.lineStyle = s end
  function G.getLineStyle() return S.lineStyle end
  function G.setLineJoin(j) record("setLineJoin", j) end
  function G.setPointSize(s) record("setPointSize", s); S.pointSize = s end
  function G.setFont(f) record("setFont", f); S.font = f end
  function G.getFont() return S.font end
  function G.setNewFont(...) local f = newFont(...); G.setFont(f); return f end
  function G.newFont(...) return newFont(...) end
  function G.setDefaultFilter(...) record("setDefaultFilter", ...) end
  function G.setColorMask(...) record("setColorMask", ...) end
  function G.setWireframe() end
  function G.setScissor(x, y, w, h)
    record("setScissor", x, y, w, h)
    if x then S.scissor = { x, y, w, h } else S.scissor = nil end
  end
  function G.intersectScissor(x, y, w, h)
    record("intersectScissor", x, y, w, h)
    if S.scissor then
      local s = S.scissor
      local x0, y0 = math.max(s[1], x), math.max(s[2], y)
      local x1, y1 = math.min(s[1] + s[3], x + w), math.min(s[2] + s[4], y + h)
      S.scissor = { x0, y0, math.max(0, x1 - x0), math.max(0, y1 - y0) }
    else
      S.scissor = { x, y, w, h }
    end
  end
  function G.getScissor() if S.scissor then return unpack(S.scissor) end return nil end
  function G.setShader(s) record("setShader", s); S.shader = s end
  function G.getShader() return S.shader end
  function G.stencil(fn, action, value, keep)
    record("stencil", action, value, keep)
    fn()
  end
  function G.setStencilTest(cmp, value) record("setStencilTest", cmp, value); S.stencil = cmp and (cmp .. tostring(value)) or nil end
  function G.getStencilTest() return S.stencil end
  function G.setDepthMode(...) record("setDepthMode", ...) end
  function G.setMeshCullMode(...) record("setMeshCullMode", ...) end
  function G.setFrontFaceWinding(...) record("setFrontFaceWinding", ...) end
  function G.clear(...) record("clear", ...) end
  function G.getStats() return { drawcalls = #F.draws, canvasswitches = 0, shaderswitches = 0, texturememory = 0 } end
  function G.captureScreenshot() end
  function G.present() end
  function G.flushBatch() end

  -- canvases
  function G.newCanvas(w, h, settings)
    local c = texture("Canvas", w or F.w, h or F.h)
    c.settings = settings
    function c.renderTo(_, fn)
      local prev = S.canvas
      G.setCanvas(c)
      fn()
      G.setCanvas(prev)
    end
    function c.newImageData() return love.image.newImageData(c.w, c.h) end
    function c.generateMipmaps() end
    function c.getMSAA() return 0 end
    return c
  end
  function G.setCanvas(c, ...)
    if type(c) == "table" and not c.__id then c = c[1] end
    record("setCanvas", c, ...)
    S.canvas = c
  end
  function G.getCanvas() return S.canvas end

  function G.newImage(src, settings)
    local w, h = 16, 16
    if type(src) == "table" and src.getDimensions then w, h = src:getDimensions() end
    local img = texture("Image", w, h)
    img.settings, img.source = settings, type(src) == "string" and src or nil
    return img
  end
  function G.newQuad(x, y, w, h, sw, sh)
    local q = newObject("Quad", { x = x, y = y, w = w, h = h, sw = sw, sh = sh })
    function q.getViewport() return q.x, q.y, q.w, q.h end
    function q.setViewport(_, nx, ny, nw, nh) q.x, q.y, q.w, q.h = nx, ny, nw, nh end
    function q.getTextureDimensions() return q.sw, q.sh end
    function q.release() end
    return q
  end
  function G.newShader(code, code2)
    local s = newObject("Shader", { code = code, code2 = code2 })
    function s.send(_, name, ...) record(s.__id .. ":send", name, ...) end
    function s.sendColor(_, name, ...) record(s.__id .. ":sendColor", name, ...) end
    function s.hasUniform() return true end
    function s.release() end
    return s
  end
  function G.validateShader() return true end

  -- sprite batches: an item is the four corners of its rectangle in the batch's units
  function G.newSpriteBatch(tex, size, usage)
    local b = newObject("SpriteBatch", { texture = tex, size = size or 1000, items = {}, color = nil })
    local function add(_, a, ...)
      local quad, x, y, r, sx, sy, ox, oy, kx, ky
      if type(a) == "table" and a.__kind == "Quad" then quad = a; x, y, r, sx, sy, ox, oy, kx, ky = ...
      else x, y, r, sx, sy, ox, oy, kx, ky = a, ... end
      record(b.__id .. ":add", quad, x, y, r, sx, sy, ox, oy, kx, ky)
      local w, h = quad and quad.w or tex.w, quad and quad.h or tex.h
      local m = drawM(x, y, r, sx, sy, ox, oy, kx, ky)
      local item = { m = m, w = w, h = h, color = b.color }
      b.items[#b.items + 1] = item
      if #b.items > b.size then F.problems[#F.problems + 1] = b.__id .. ": more sprites than its size " .. b.size end
      return #b.items
    end
    b.add = add
    function b.set(_, id, ...)
      local saved = b.items
      b.items = {}
      add(b, ...)
      local item = b.items[1]
      b.items = saved
      b.items[id] = item
    end
    function b.clear() record(b.__id .. ":clear"); b.items = {} end
    function b.setColor(_, r, g, bb, a)
      if type(r) == "table" then r, g, bb, a = r[1], r[2], r[3], r[4] end
      record(b.__id .. ":setColor", r, g, bb, a)
      b.color = r and { r, g, bb, a or 1 } or nil
    end
    function b.getCount() return #b.items end
    function b.getBufferSize() return b.size end
    function b.setBufferSize(_, n) b.size = n end
    function b.flush() end
    function b.setTexture(_, t) b.texture = t; tex = t end
    function b.getTexture() return b.texture end
    function b.release() return true end
    return b
  end

  function G.newMesh(vertices, mode, usage)
    local m = newObject("Mesh", { vertices = type(vertices) == "table" and vertices or {}, mode = mode })
    function m.setTexture(_, t) m.texture = t end
    function m.setVertices(_, v) m.vertices = v end
    function m.setVertex(_, i, v) m.vertices[i] = v end
    function m.getVertexCount() return #m.vertices end
    function m.setDrawRange() end
    function m.setVertexMap() end
    function m.release() end
    return m
  end

  -- drawing
  function G.draw(obj, a, ...)
    local quad
    local x, y, r, sx, sy, ox, oy, kx, ky
    if type(a) == "table" and a.__kind == "Quad" then quad = a; x, y, r, sx, sy, ox, oy, kx, ky = ...
    else x, y, r, sx, sy, ox, oy, kx, ky = a, ... end
    record("draw", obj, quad, x, y, r, sx, sy, ox, oy, kx, ky)
    if type(obj) ~= "table" or not obj.__kind then error("love.graphics.draw: not a drawable: " .. tostring(obj), 2) end
    local m = mul(S.m, drawM(x or 0, y or 0, r, sx, sy, ox, oy, kx, ky))
    if obj.__kind == "SpriteBatch" then
      for _, it in ipairs(obj.items) do box("sprite", 0, 0, it.w, it.h, mul(m, it.m)) end
    elseif obj.__kind == "Mesh" then
      local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
      for _, v in ipairs(obj.vertices) do
        x0, y0, x1, y1 = math.min(x0, v[1]), math.min(y0, v[2]), math.max(x1, v[1]), math.max(y1, v[2])
      end
      if x0 <= x1 then box("mesh", x0, y0, x1, y1, m) end
    else
      if obj.released then F.problems[#F.problems + 1] = "draw of a released " .. obj.__id end
      local w, h = quad and quad.w or obj.w, quad and quad.h or obj.h
      box("draw", 0, 0, w, h, m)
    end
  end
  function G.rectangle(mode, x, y, w, h, rx, ry, seg)
    record("rectangle", mode, x, y, w, h, rx, ry, seg)
    box("rectangle", x, y, x + w, y + h)
  end
  function G.circle(mode, x, y, radius, seg)
    record("circle", mode, x, y, radius, seg)
    box("circle", x - radius, y - radius, x + radius, y + radius)
  end
  function G.ellipse(mode, x, y, rx, ry, seg)
    record("ellipse", mode, x, y, rx, ry, seg)
    box("ellipse", x - rx, y - (ry or rx), x + rx, y + (ry or rx))
  end
  function G.arc(mode, a, ...)
    local x, y, radius
    if type(a) == "string" then x, y, radius = ... else x, y, radius = a, ... end
    record("arc", mode, a, ...)
    box("arc", x - radius, y - radius, x + radius, y + radius)
  end
  function G.polygon(mode, ...)
    local list = flat(...)
    record("polygon", mode, list)
    points("polygon", list)
  end
  function G.line(...)
    local list = flat(...)
    record("line", list)
    points("line", list)
  end
  function G.points(...)
    local list = flat(...)
    record("points", list)
    points("points", list)
  end
  local function textBox(op, s, x, y, limit, lines, r, sx, sy, ox, oy, kx, ky)
    local font = S.font or F.defaultFont
    local w = limit or font:getWidth(tostring(s))
    local h = font:getHeight() * (lines or 1)
    box(op, 0, 0, w, h, mul(S.m, drawM(x or 0, y or 0, r, sx, sy, ox, oy, kx, ky)))
  end
  function G.print(s, x, y, r, sx, sy, ox, oy, kx, ky)
    record("print", s, x, y, r, sx, sy, ox, oy, kx, ky)
    if type(s) == "table" then s = table.concat(s) end
    textBox("print", s, x, y, nil, 1, r, sx, sy, ox, oy, kx, ky)
  end
  function G.printf(s, x, y, limit, align, r, sx, sy, ox, oy, kx, ky)
    record("printf", s, x, y, limit, align, r, sx, sy, ox, oy, kx, ky)
    if type(s) == "table" then s = table.concat(s) end
    local _, lines = (S.font or F.defaultFont):getWrap(tostring(s), limit)
    textBox("printf", s, x, y, limit, math.max(1, #lines), r, sx, sy, ox, oy, kx, ky)
  end

  -- love.math, love.image, love.timer
  love.math = love.math or {}
  function love.math.colorFromBytes(r, g, b, a) return r / 255, g / 255, b / 255, a and a / 255 or nil end
  function love.math.colorToBytes(r, g, b, a) return floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5), a and floor(a * 255 + 0.5) end
  function love.math.random(...) return math.random(...) end
  function love.math.noise(x, y) return (math.sin((x or 0) * 12.9898 + (y or 0) * 78.233) + 1) / 2 end
  love.image = love.image or {}
  function love.image.newImageData(w, h)
    local d = newObject("ImageData", { w = w, h = h, px = {} })
    function d.getWidth() return d.w end
    function d.getHeight() return d.h end
    function d.getDimensions() return d.w, d.h end
    function d.setPixel(_, x, y, r, g, b, a)
      if x < 0 or y < 0 or x >= d.w or y >= d.h then error("ImageData:setPixel out of range " .. x .. "," .. y, 2) end
      d.px[y * d.w + x] = { r, g, b, a }
    end
    function d.getPixel(_, x, y) local p = d.px[y * d.w + x]; if p then return unpack(p) end return 0, 0, 0, 0 end
    function d.mapPixel(_, fn)
      for y = 0, d.h - 1 do for x = 0, d.w - 1 do d.px[y * d.w + x] = { fn(x, y, d:getPixel(x, y)) } end end
    end
    function d.paste() end
    function d.release() end
    return d
  end

  local clockOn, tick = true, 0
  local realGetTime = love.timer and love.timer.getTime
  local realRandom = math.random
  function F.clock(on)
    clockOn = on
  end
  love.timer = love.timer or {}
  love.timer.getTime = function()
    if clockOn then tick = tick + 0.001 end
    if not clockOn and realGetTime then return realGetTime() end
    return tick
  end
  love.timer.getDelta = function() return 1 / 60 end
  love.timer.getFPS = function() return 60 end
  F.realRandom = realRandom

  function F.setScreen(w, h, dpi) F.w, F.h, F.dpi = w, h, dpi or F.dpi end

  F.reset()
  fakelove.installed = F
  return F
end

return fakelove
