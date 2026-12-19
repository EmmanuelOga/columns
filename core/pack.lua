-- core.pack: plain data <-> a compact string. Used by core.timeline for its keyframes (a packed
-- state is about a tenth of the size of the table). Pure Lua 5.1, no globals.
--
--   pack.encode(value, skip) -> string    value: an integer, a string, a boolean or a table of
--                                          those (string or integer keys, no cycles, no shared
--                                          tables). skip (optional): a key left out of the
--                                          top-level table (core.timeline passes "level").
--   pack.decode(text)        -> value     a new value, equal to the one encoded (deepEqual)
--
-- Anything else (a float, a function, a metatable's behaviour) is an error from encode: the
-- core keeps every number an integer, and a packed float could not come back exactly.
--
-- Format: an integer is its decimal digits and ";", a string "s<length>:<bytes>", true "T",
-- false "F", a table "{" its array part 1..n "|" key value pairs "}" (string and integer keys
-- encoded like values). In the array part a run of two or more zeros is "z<count>;" (boards
-- are mostly holes, and a hole is 0).

local pack = {}

local floor, format, byte, sub, find = math.floor, string.format, string.byte, string.sub, string.find

local function put(v, out, n)
  local t = type(v)
  if t == "number" then
    if v ~= v or v ~= floor(v) or v >= 2^53 or v <= -2^53 then error("core.pack: not an integer: " .. tostring(v), 0) end
    n = n + 1; out[n] = format("%.0f;", v)
  elseif t == "string" then
    n = n + 1; out[n] = "s" .. #v .. ":" .. v
  elseif t == "boolean" then
    n = n + 1; out[n] = v and "T" or "F"
  elseif t == "table" then
    error("core.pack: internal", 0)
  else
    error("core.pack: cannot pack a " .. t, 0)
  end
  return n
end

local function putTable(tbl, out, n, skip)
  n = n + 1; out[n] = "{"
  local len = 0 -- the array part: 1..len all present (# is ambiguous with holes)
  while tbl[len + 1] ~= nil do len = len + 1 end
  local i = 1
  while i <= len do
    local v = tbl[i]
    if v == 0 and tbl[i + 1] == 0 and i + 1 <= len then
      local j = i
      while j + 1 <= len and tbl[j + 1] == 0 do j = j + 1 end
      n = n + 1; out[n] = format("z%d;", j - i + 1)
      i = j + 1
    else
      if type(v) == "table" then n = putTable(v, out, n) else n = put(v, out, n) end
      i = i + 1
    end
  end
  n = n + 1; out[n] = "|"
  for k, v in pairs(tbl) do
    local inArray = type(k) == "number" and k >= 1 and k <= len and k == floor(k)
    if not inArray and k ~= skip then
      if type(k) ~= "string" and type(k) ~= "number" then error("core.pack: a key of type " .. type(k), 0) end
      n = put(k, out, n)
      if type(v) == "table" then n = putTable(v, out, n) else n = put(v, out, n) end
    end
  end
  n = n + 1; out[n] = "}"
  return n
end

function pack.encode(value, skip)
  local out = {}
  if type(value) == "table" then putTable(value, out, 0, skip) else put(value, out, 0) end
  return table.concat(out)
end

local B_LBRACE, B_RBRACE, B_BAR, B_S, B_T, B_F, B_Z = byte("{"), byte("}"), byte("|"), byte("s"), byte("T"), byte("F"), byte("z")

-- reads one value at position i; returns the value and the next position.
local get
get = function(text, i)
  local c = byte(text, i)
  if c == B_LBRACE then
    local t, n = {}, 0
    i = i + 1
    c = byte(text, i)
    while c ~= B_BAR do
      if c == B_Z then
        local e = find(text, ";", i, true)
        for _ = 1, tonumber(sub(text, i + 1, e - 1)) do n = n + 1; t[n] = 0 end
        i = e + 1
      else
        local v
        v, i = get(text, i)
        n = n + 1; t[n] = v
      end
      c = byte(text, i)
    end
    i = i + 1
    while byte(text, i) ~= B_RBRACE do
      local k, v
      k, i = get(text, i)
      v, i = get(text, i)
      t[k] = v
    end
    return t, i + 1
  elseif c == B_S then
    local colon = find(text, ":", i, true)
    local len = tonumber(sub(text, i + 1, colon - 1))
    return sub(text, colon + 1, colon + len), colon + len + 1
  elseif c == B_T then
    return true, i + 1
  elseif c == B_F then
    return false, i + 1
  end
  local e = find(text, ";", i, true)
  if not e then error("core.pack: bad text at " .. i, 0) end
  return tonumber(sub(text, i, e - 1)), e + 1
end

function pack.decode(text)
  local v, i = get(text, 1)
  if i ~= #text + 1 then error("core.pack: trailing text at " .. i, 2) end
  return v
end

return pack
