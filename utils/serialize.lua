-- simple serializer adapted from the one on the pil book, for our humble needs.
-- converts a table to a storable string.

local KEYWORDS = {}
for word in string.gmatch([[and break do else elseif end false for function goto if in
  local nil not or repeat return then true until while]], "%a+") do KEYWORDS[word] = true end

-- name = value for identifier-like strings, ["..."] for other strings, [n] for numbers.
local function key(k)
  if type(k) == "string" then
    if string.match(k, "^[%a_][%w_]*$") and not KEYWORDS[k] then return k end
    return "[" .. string.format("%q", k) .. "]"
  elseif type(k) == "number" then
    return "[" .. tostring(k) .. "]"
  else
    error("cannot serialize a key of type " .. type(k))
  end
end

local function write(o, out)
  if type(o) == "number" or type(o) == "boolean" then
    out[#out + 1] = tostring(o)

  elseif type(o) == "string" then
    out[#out + 1] = string.format("%q", o)

  elseif type(o) == "table" then
    out[#out + 1] = "{\n"
    for k, v in pairs(o) do
      out[#out + 1] = " " .. key(k) .. " = "
      write(v, out)
      out[#out + 1] = ",\n"
    end
    out[#out + 1] = "}\n"

  else
    error("cannot serialize a " .. type(o))
  end
end

local function serialize(o)
  local out = {}
  write(o, out)
  return table.concat(out)
end

return serialize
