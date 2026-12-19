-- game.skins.chill.sky: Chill's background: a dusk gradient with slow drifting haze, a faint warm
-- glow low on the screen and a vignette. Pure ambience: it drifts on wall time (sky.advance), never
-- on the playhead. LÖVE drawing.
--
--   sky.load(wanted)       wanted false: the plain path only (also when the shader fails)
--   sky.resize(L)          (L: the layout)
--   sky.advance(dt, still) wall time; still = true holds the haze where it is
--   sky.draw()             the whole screen (call it inside services.ambient)
--   sky.vignette(alpha)    the vignette alone, darker (the rewind)
--   sky.unload()
--   sky.usingShader() -> boolean
--
-- Two paths draw the same picture. The shader (GLSL for LÖVE 11.5) computes everything per pixel,
-- with value-noise haze and a dither of +-1/255 that keeps the gentle gradient free of banding.
-- The plain path, used when the shader is off or does not compile, draws a vertex-coloured mesh
-- and a small generated haze texture stretched and drifting over it, and the vignette image.

local LG = love.graphics
local colors = require("game.skins.chill.colors")

local sky = {}

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

local SHADER = [[
extern vec3 top;
extern vec3 mid;
extern vec3 low;
extern vec3 warm;
extern vec2 aspect;
extern float time;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  float a = hash(i), b = hash(i + vec2(1.0, 0.0)), c = hash(i + vec2(0.0, 1.0)), d = hash(i + vec2(1.0, 1.0));
  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float fbm(vec2 p) {
  float s = 0.0;
  float a = 0.5;
  for (int i = 0; i < 4; i++) { s += a * noise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; }
  return s;
}
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
  float y = uv.y;
  vec3 c = y < 0.55 ? mix(top, mid, smoothstep(0.0, 0.55, y)) : mix(mid, low, smoothstep(0.55, 1.0, y));
  vec2 p = uv * aspect * 2.4;
  float h1 = fbm(p + vec2(time * 0.010, time * 0.003));
  float h2 = fbm(p * 1.7 + vec2(-time * 0.006, time * 0.004) + 4.0);
  float haze = smoothstep(0.42, 0.9, h1 * 0.65 + h2 * 0.45);
  c = mix(c, vec3(0.52, 0.47, 0.72), haze * 0.11);
  float g = exp(-pow((1.0 - y) / 0.32, 2.0));
  c += warm * g * 0.085;
  vec2 v = (uv - 0.5) * vec2(1.0, 1.1);
  c *= 1.0 - smoothstep(0.42, 0.95, length(v)) * 0.5;
  c += (hash(sc) + hash(sc + 17.31) - 1.0) / 255.0;
  return vec4(c, 1.0) * color;
}
]]

local shader
local L
local mesh, screenMesh, hazeImage, hazeQuad, vignetteImage
local time = 0

local function release(o) if o and o.release then o:release() end end

local function send(name, ...)
  if shader:hasUniform(name) then shader:send(name, ...) end
end

function sky.load(wanted)
  shader = nil
  if wanted then
    local ok, s = pcall(LG.newShader, SHADER)
    if ok and s then shader = s end
  end
  if shader then
    send("top", colors.SKY_TOP)
    send("mid", colors.SKY_MID)
    send("low", colors.SKY_LOW)
    send("warm", colors.HORIZON)
  end
end

function sky.usingShader() return shader ~= nil end

local function free()
  release(mesh); release(screenMesh); release(hazeImage); release(vignetteImage)
  mesh, screenMesh, hazeImage, hazeQuad, vignetteImage = nil, nil, nil, nil, nil
end

-- a smooth noise of the plain path (value noise on a hash), tileable with period n
local function hash2(x, y)
  local h = math.sin(x * 127.1 + y * 311.7) * 43758.5453
  return h - floor(h)
end
local function tileNoise(x, y, n)
  local x0, y0 = floor(x), floor(y)
  local fx, fy = x - x0, y - y0
  fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
  local function h(i, j) return hash2(i % n, j % n) end
  local a, b, c, d = h(x0, y0), h(x0 + 1, y0), h(x0, y0 + 1), h(x0 + 1, y0 + 1)
  return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
end

function sky.resize(layout)
  free()
  L = layout
  local w, h = L.w, L.h
  if shader then
    send("aspect", { w / max(1, h), 1 })
    -- the shader's screen: texture coordinates 0 .. 1, white
    screenMesh = LG.newMesh({ { 0, 0, 0, 0 }, { w, 0, 1, 0 }, { w, h, 1, 1 }, { 0, h, 0, 1 } }, "fan", "static")
  end
  -- the plain path: the gradient ...
  local function v(x, y, c, a) return { x, y, 0, 0, c[1], c[2], c[3], a or 1 } end
  local t, m, l = colors.SKY_TOP, colors.SKY_MID, colors.SKY_LOW
  local wm = colors.HORIZON
  local lowWarm = { l[1] + wm[1] * 0.06, l[2] + wm[2] * 0.06, l[3] + wm[3] * 0.06 }
  mesh = LG.newMesh({
    v(0, 0, t), v(w, 0, t), v(w, h * 0.55, m), v(0, h * 0.55, m),
    v(0, h * 0.55, m), v(w, h * 0.55, m), v(w, h, lowWarm), v(0, h, lowWarm),
  }, "triangles", "static")
  mesh:setVertexMap(1, 2, 3, 1, 3, 4, 5, 6, 7, 5, 7, 8)
  -- ... the haze: a small tileable noise, lilac, stretched over the screen
  local n = 64
  local data = love.image.newImageData(n, n)
  for y = 0, n - 1 do
    for x = 0, n - 1 do
      local f = tileNoise(x / 8, y / 8, 8) * 0.65 + tileNoise(x / 4 + 3, y / 4 + 5, 16) * 0.35
      local a = max(0, min(1, (f - 0.42) / 0.45))
      a = a * a * (3 - 2 * a) * 0.11
      data:setPixel(x, y, 0.52 * a, 0.47 * a, 0.72 * a, a)
    end
  end
  hazeImage = LG.newImage(data)
  hazeImage:setFilter("linear", "linear")
  hazeImage:setWrap("repeat", "repeat")
  hazeQuad = LG.newQuad(0, 0, n, n, n, n)
  -- ... the vignette
  local vw, vh = 64, max(8, floor(64 * h / max(1, w)))
  local vd = love.image.newImageData(vw, vh)
  for y = 0, vh - 1 do
    for x = 0, vw - 1 do
      local dx, dy = (x + 0.5) / vw - 0.5, ((y + 0.5) / vh - 0.5) * 1.1
      local d = sqrt(dx * dx + dy * dy)
      local k = max(0, min(1, (d - 0.42) / 0.53))
      vd:setPixel(x, y, 0, 0, 0, k * k * (3 - 2 * k) * 0.5)
    end
  end
  vignetteImage = LG.newImage(vd)
  vignetteImage:setFilter("linear", "linear")
end

function sky.advance(dt, still)
  if not still then time = (time + dt) % 100000 end
end

local function drawVignette(alpha)
  local vw, vh = vignetteImage:getDimensions()
  LG.setColor(1, 1, 1, alpha)
  LG.draw(vignetteImage, 0, 0, 0, L.w / vw, L.h / vh)
end

function sky.draw()
  LG.setBlendMode("alpha")
  LG.setColor(1, 1, 1, 1)
  if shader then
    send("time", time)
    LG.setShader(shader)
    LG.draw(screenMesh)
    LG.setShader()
    return
  end
  LG.draw(mesh)
  -- two layers of haze drifting slowly at different scales
  local n = 64
  LG.setBlendMode("alpha", "premultiplied")
  local scale = max(L.w, L.h) / n / 2.4 * 2
  for k = 1, 2 do
    local s = scale * (k == 1 and 1 or 0.6)
    local ox, oy = time * (k == 1 and 0.010 or -0.006) * n * 2.4, time * (k == 1 and 0.003 or 0.004) * n * 2.4
    hazeQuad:setViewport(ox, oy + k * 17, L.w / s, L.h / s, n, n)
    LG.setColor(k == 1 and 0.65 or 0.45, k == 1 and 0.65 or 0.45, k == 1 and 0.65 or 0.45, k == 1 and 0.65 or 0.45)
    LG.draw(hazeImage, hazeQuad, 0, 0, 0, s, s)
  end
  LG.setBlendMode("alpha")
  drawVignette(1)
end

function sky.vignette(alpha) drawVignette(alpha) end

function sky.unload()
  free()
  release(shader)
  shader = nil
end

return sky
