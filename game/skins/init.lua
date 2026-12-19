-- game.skins: the looks of the game screen, and how to write one.
--
-- A skin draws the game screen of a level, one frame at a time, from plain data: game.frame's
-- data for the playhead (a pure function of the timeline and the playhead time T, so it also runs
-- backwards), the level's static information and the layout. The LÖVE adapter (game/single.lua)
-- hands every frame to the skin host (game/skins/host.lua), which runs the skin the player chose
-- in Options > Visuals > Skin. Menus, intros and credits are not drawn by skins.
--
-- ADDING A SKIN: a directory game/skins/<name>/ with an init.lua that returns the skin table
-- below. It is found by its directory (no list to edit). Requiring init.lua must not touch
-- love.graphics (the menu lists skins by requiring them): make everything in load.
--
-- THE SKIN TABLE
--   title              the name shown in the menu ("Classic+")
--   order              optional: position in the menu, lower first (default 100; Classic is 0)
--   load(ctx)          once, before anything else. ctx = {
--                        name, dir       the skin's directory name and path ("game/skins/<name>")
--                        layout          the layout (below), the same table resize gets
--                        settings        the player's visual settings (below): a table the host
--                                        keeps current, so read it when drawing, don't copy it
--                        services        what the game lends the skin (below) }
--                      Make textures, canvases, sprite batches, meshes, shaders here.
--   unload()           another skin takes over (or the game screen goes): drop what load made.
--                      The skin may be loaded again later.
--   resize(layout)     the window changed size; also called once right after load. Remake what
--                      is sized from the layout (canvases, sprite sheets, fonts of its own).
--   update(dt, T)      once per frame, before draw: dt seconds of wall time since the last frame,
--                      T the playhead of the frame about to be drawn (ticks, 60 a second; it runs
--                      backwards during a rewind and stands still in slow motion's pauses).
--   draw(frame, info, layout)   draw the whole game screen for this frame, background included
--                      (or delegated to services.backdrop). Must leave the graphics state as it
--                      found it (see RULES).
-- Optional:
--   layout(base) -> L  a layout of its own: base is the shared one; return a table of the same
--                      structure (the board elsewhere, other cell size ...). The default: base.
--   enter() / leave()  the game screen is shown again / left (pause, menus, the end of a level).
--
-- WHAT A SKIN GETS (and nothing else: no session, timeline, simulation, game.constants, globals
-- or other skins; pure helpers are fine: core.cell to read cells, game.view, utils.*, tweener.*,
-- game.skins.kit.* and game.skins.layout)
--   frame   game.frame's data (see the header of game/frame.lua for every field):
--           T, tick, phase ("falling", "clearing", "settling", "won", "over")
--           gems: { source, cell, x, y, scale, ... } in drawing order; source "board" |
--             "falling" | "vanishing" (cleared, scale 1 .. 0, p = the clear's progress 0 .. 1,
--             highlight = a colour) | "flash" (cleared but staying: drawn over its board gem) |
--             "piece" (blink, blinkOn: draw it only when not blink or blinkOn; slot 1 .. 3);
--             hidden = true: in the hidden rows, not to be drawn. x is a column, y a row
--             (1 = top, hidden rows included), both may be fractional. cell: a core.cell
--             integer (kinds normal, wild, burn, obstacle, wall; normal gems have a colour 1 .. 6,
--             stays (a counter: cleared stays - 1 more times), bomb directions, pinned, selected)
--           piece = nil | { x, y, blink, blinkOn }   where the falling piece's top cell is drawn
--           ghost = nil | { x, y }     where the piece would come to rest if dropped now (y is
--                                      the row of its top cell; x follows the drawn piece)
--           particles = { n, x[], y[], size[], angle[], alpha[], color[], id[] } (gem units from
--                       the board's top left corner, hidden rows included)
--           shake = { x, y, level }: x, y in -1 .. 1 (jumping each tick), level 0 .. 1 their
--             strength (smooth); thunder = alpha of the white flash (0 .. 1)
--           osd = nil | { text, pos }  the big message, pos -1 above the screen .. 0 centred .. 1
--                       below; info = { lines = { text, ... } oldest first, light = the newest
--                       line's brightness }; score = { shown, target, rolling }; timer = nil |
--                       the timer's number; next = { top, middle, bottom } cells; danger =
--                       boolean (something in the danger zone); stats = colour percentages;
--                       stripes = boolean (a big combo: the striped background);
--                       indicator = nil | { rate, rewinding } (the playback rate is not 1)
--   info    the level: { number, name, message, timer = boolean, music, background = the
--           backdrop mode it asks for (the endless level changes it every few minutes) }
--   layout  game.skins.layout.compute's table: w, h (screen, DPI-scaled units), dpi (device
--           pixels per unit), cell (a gem's side), board = { x, y, w, h, cols, rows, hidden,
--           danger }, hud = { score = { x, y } (right-aligned there), next, stats, timer, level,
--           info, levelNoTimer, infoNoTimer = { x, y, w, h } }, shake (units at full shake).
--           Board position of column x, row y: board.x + (x - 1) * cell,
--           board.y + (y - 1 - board.hidden) * cell.
--   settings  { particles, shake, thunder, showNext, showStats, showInfo (booleans),
--             backgroundCellSize (0: no animated backdrop), skin (the chosen skin's name) }
--   services
--     fonts        { default, bold, medium, small, lcd, osd, menus, title, score }: the game's
--                  fonts, remade on resize (read them when drawing)
--     path(rel)    "game/skins/<name>/<rel>"; image(rel), font(rel, size), read(rel): load an
--                  asset from the skin's own directory
--     hash(a, b, c, d) -> [0, 1)   a deterministic hash of up to four integers (game.frame.hash)
--     noise(x, y, seed) -> [0, 1)  smooth value noise (deterministic)
--     backdrop     the shared animated low-resolution background (the menus' one):
--                  backdrop.draw(mode) draws it over the whole screen (mode: one of
--                  backdrop.modes, e.g. info.background; settings.backgroundCellSize 0 gives
--                  a plain dark fill); it runs on wall time. It leaves the colour white and the
--                  blend mode "alpha"
--     ambient(fn)  runs fn(): drawing driven by wall time (background ambience only) goes in
--                  here, so the skin test does not take it for a hidden clock
--     log(text)    a line on the console
--
-- RULES (tests/skins_test.lua checks every installed skin against them, headless)
--   * time: everything that is part of how the game's objects look (glitter, colour cycling,
--     pulsing arrows, flicker, marching outlines) is a function of frame.T, so it runs backwards
--     in a rewind and the same frame always looks the same; only background ambience may use
--     wall time (update's dt, inside services.ambient). Drawing one frame twice must issue the
--     same calls. No math.random, os.time, os.clock or love.timer in draw.
--   * every gem of frame.gems that is to be shown is drawn near its place on the board;
--   * draw leaves the state as it found it: the transform stack balanced (push / pop), no
--     canvas, no shader, no scissor, colour white, blend mode "alpha" (premultiplied: no),
--     line width 1 when it found 1, the same font;
--   * no error on any frame: every cell kind, an empty board, game over, a win, a rewind, tiny
--     and very wide windows.
-- A skin that raises an error while loading or drawing is replaced by Classic (with a note on the
-- console and on screen); the game goes on.
--
-- THE REGISTRY (used by the host and the visuals menu)
--   skins.DIR, skins.DEFAULT ("classic")
--   skins.list() -> { { name, title, order, module }, ... } every skin that loads, Classic first
--   skins.register(name, module)   adds a skin that lives elsewhere (module: a require path; the
--                                  smoke test's broken skin); module nil removes it again
--   skins.get(name) -> skin table, or nil and an error message
--   skins.check(skin) -> nil, or what is missing

local files = require("game.files")

local skins = {}

skins.DIR = "game/skins"
skins.DEFAULT = "classic"

local extra = {} -- name -> module path (skins.register)

local function modulePath(name)
  if extra[name] then return extra[name] end
  return "game.skins." .. name
end

function skins.register(name, module)
  extra[name] = module -- (nil: removed)
end

local REQUIRED = { "load", "unload", "resize", "update", "draw" }

function skins.check(skin)
  if type(skin) ~= "table" then return "init.lua does not return a table" end
  if type(skin.title) ~= "string" then return "no title" end
  for _, f in ipairs(REQUIRED) do
    if type(skin[f]) ~= "function" then return "no function " .. f end
  end
  return nil
end

function skins.get(name)
  if type(name) ~= "string" or not name:match("^[%w_%-]+$") then return nil, "not a skin name: " .. tostring(name) end
  local ok, skin = pcall(require, modulePath(name))
  if not ok then return nil, tostring(skin) end
  local problem = skins.check(skin)
  if problem then return nil, problem end
  return skin
end

-- the names of the directories with an init.lua, and the registered ones
local function names()
  local out, seen = {}, {}
  for _, entry in ipairs(files.list(skins.DIR)) do
    if files.exists(skins.DIR .. "/" .. entry .. "/init.lua") and not seen[entry] then
      out[#out + 1], seen[entry] = entry, true
    end
  end
  for name in pairs(extra) do
    if not seen[name] then out[#out + 1], seen[name] = name, true end
  end
  return out
end

function skins.list()
  local out = {}
  for _, name in ipairs(names()) do
    local skin, err = skins.get(name)
    if skin then
      out[#out + 1] = { name = name, title = skin.title, order = skin.order or 100, module = modulePath(name) }
    else
      print("Skin '" .. name .. "' cannot be used: " .. tostring(err))
    end
  end
  table.sort(out, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    if a.title ~= b.title then return a.title < b.title end
    return a.name < b.name
  end)
  return out
end

return skins
