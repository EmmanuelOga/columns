-- frontends.tui.keys: a pure decoder from the bytes a terminal sends to key events and game
-- actions, with the hold logic. Terminals report key presses (and the keyboard's own repeats)
-- but no releases, so:
--   * tap actions (move, rotate, soft and hard drop, mark, pause) are a press and an immediate
--     release per key received: the terminal's key repeat gives the repeats;
--   * hold actions (rewind) are held from the first key until no repeat of it arrives for a
--     while: HOLD_FIRST seconds before the first repeat (the keyboard's repeat delay), then
--     HOLD_REPEAT seconds between repeats (or 2.5 times the interval seen, if longer).
--
--   local d = keys.new(o)          o = { map = key -> action (keys.MAP), holds = action -> true
--                                  (keys.HOLDS), holdFirst, holdRepeat, escWait }
--   keys.feed(d, bytes, now) -> events   bytes received at time now (seconds)
--   keys.poll(d, now) -> events          the releases and lone escapes due by now
--   keys.release(d) -> events            releases of everything held (leaving a screen)
--   keys.parse(bytes) -> names, rest     key names in bytes, and an unfinished escape sequence
--   keys.bytes(name) -> what the terminal sends for a key name (scripts, tests)
-- events: { kind = "press" | "release", action = ..., key = name } for mapped keys (a tap: a
-- press and a release), and { kind = "key", key = name } for every key (menus).
-- Key names: "left" "right" "up" "down" "home" "end" "pageup" "pagedown" "enter" "escape"
-- "space" "backspace" "tab" "f1".."f4" "ctrl-c" "ctrl-d" ..., and printable characters as
-- themselves ("a", "Z", "[").

local keys = {}

keys.HOLD_FIRST = 0.6   -- seconds: longer than most keyboards' repeat delay
keys.HOLD_REPEAT = 0.12 -- seconds: longer than most repeat intervals
keys.ESC_WAIT = 0.05    -- seconds: a lone escape, unless more bytes follow

keys.MAP = {
  left = "left", right = "right", up = "rotateUp", down = "softDrop", space = "hardDrop",
  z = "rotateDown", x = "rotateUp", a = "left", d = "right", w = "rotateUp", s = "softDrop",
  backspace = "rewind", r = "rewind",
  m = "mark", f2 = "mark",
  p = "pause", escape = "pause",
}
keys.HOLDS = { rewind = true }

local CSI = {
  A = "up", B = "down", C = "right", D = "left", H = "home", F = "end",
  P = "f1", Q = "f2", R = "f3", S = "f4",
}
local TILDE = { ["1"] = "home", ["2"] = "insert", ["3"] = "delete", ["4"] = "end", ["5"] = "pageup", ["6"] = "pagedown",
                ["7"] = "home", ["8"] = "end", ["11"] = "f1", ["12"] = "f2", ["13"] = "f3", ["14"] = "f4" }

-- the key names in bytes; rest: an escape sequence not finished yet (more bytes may come)
function keys.parse(bytes)
  local out, i, n = {}, 1, #bytes
  while i <= n do
    local b = string.byte(bytes, i)
    if b == 27 then
      local nx = string.sub(bytes, i + 1, i + 1)
      if nx == "" then return out, string.sub(bytes, i) end -- a lone escape so far
      if nx == "[" or nx == "O" then
        -- CSI / SS3: parameters (digits and ;) then a final byte
        local j = i + 2
        while j <= n and string.find(string.sub(bytes, j, j), "[%d;]") do j = j + 1 end
        if j > n then return out, string.sub(bytes, i) end
        local final = string.sub(bytes, j, j)
        local params = string.sub(bytes, i + 2, j - 1)
        if final == "~" then
          out[#out + 1] = TILDE[string.match(params, "^(%d+)") or ""] or "unknown"
        else
          out[#out + 1] = CSI[final] or "unknown"
        end
        i = j + 1
      elseif nx == "\27" then
        out[#out + 1] = "escape"
        i = i + 1
      else
        out[#out + 1] = "alt-" .. nx -- (alt + key)
        i = i + 2
      end
    elseif b == 127 or b == 8 then out[#out + 1] = "backspace"; i = i + 1
    elseif b == 13 or b == 10 then out[#out + 1] = "enter"; i = i + 1
    elseif b == 9 then out[#out + 1] = "tab"; i = i + 1
    elseif b == 32 then out[#out + 1] = "space"; i = i + 1
    elseif b < 32 then out[#out + 1] = "ctrl-" .. string.char(b + 96); i = i + 1
    else
      local c = string.match(bytes, "^[%z\1-\127\194-\244][\128-\191]*", i)
      out[#out + 1] = c
      i = i + #c
    end
  end
  return out, ""
end

local BYTES = { left = "\27[D", right = "\27[C", up = "\27[A", down = "\27[B", home = "\27[H", ["end"] = "\27[F",
                pageup = "\27[5~", pagedown = "\27[6~", enter = "\r", escape = "\27", space = " ", backspace = "\127",
                tab = "\t", f1 = "\27OP", f2 = "\27OQ", f3 = "\27OR", f4 = "\27OS" }
function keys.bytes(name)
  if BYTES[name] then return BYTES[name] end
  local c = string.match(name, "^ctrl%-(%a)$")
  if c then return string.char(string.byte(c) - 96) end
  return name
end

function keys.new(o)
  o = o or {}
  return { map = o.map or keys.MAP, holds = o.holds or keys.HOLDS, holdFirst = o.holdFirst or keys.HOLD_FIRST,
           holdRepeat = o.holdRepeat or keys.HOLD_REPEAT, escWait = o.escWait or keys.ESC_WAIT,
           pending = "", pendingAt = nil, held = {} }
end

local function key(d, name, now, out)
  out[#out + 1] = { kind = "key", key = name }
  local action = d.map[name]
  if not action then return end
  if d.holds[action] then
    local h = d.held[action]
    if h then
      -- a repeat of a held key: it stays held
      if h.repeats > 0 then h.interval = now - h.last end
      h.repeats, h.last = h.repeats + 1, now
    else
      d.held[action] = { since = now, last = now, repeats = 0, key = name }
      out[#out + 1] = { kind = "press", action = action, key = name }
    end
  else
    out[#out + 1] = { kind = "press", action = action, key = name }
    out[#out + 1] = { kind = "release", action = action, key = name }
  end
end

function keys.poll(d, now)
  local out = {}
  if d.pending ~= "" and now - d.pendingAt >= d.escWait then
    -- nothing followed: whatever is there is what it is (a lone escape, a cut sequence)
    local text = d.pending
    d.pending, d.pendingAt = "", nil
    if text == "\27" then key(d, "escape", now, out) else key(d, "unknown", now, out) end
  end
  local actions = {}
  for action in pairs(d.held) do actions[#actions + 1] = action end
  table.sort(actions)
  for _, action in ipairs(actions) do
    local h = d.held[action]
    local timeout = h.repeats == 0 and d.holdFirst or math.max(d.holdRepeat, 2.5 * (h.interval or 0))
    if now - h.last > timeout then
      d.held[action] = nil
      out[#out + 1] = { kind = "release", action = action, key = h.key }
    end
  end
  return out
end

function keys.feed(d, bytes, now)
  local out = {}
  if bytes == nil or bytes == "" then return keys.poll(d, now) end
  local text = d.pending .. bytes
  local names, rest = keys.parse(text)
  for _, name in ipairs(names) do key(d, name, now, out) end
  if rest ~= "" then
    if d.pending == "" or d.pendingAt == nil then d.pendingAt = now end
    d.pending = rest
  else
    d.pending, d.pendingAt = "", nil
  end
  for _, e in ipairs(keys.poll(d, now)) do out[#out + 1] = e end
  return out
end

function keys.release(d)
  local out = {}
  local actions = {}
  for action in pairs(d.held) do actions[#actions + 1] = action end
  table.sort(actions)
  for _, action in ipairs(actions) do
    out[#out + 1] = { kind = "release", action = action, key = d.held[action].key }
    d.held[action] = nil
  end
  return out
end

function keys.isHeld(d, action) return d.held[action] ~= nil end

return keys
