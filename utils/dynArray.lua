local dynArray

local dynArrayMeta = {
  __index = function(self, key)
    local new = dynArray()
    self[key] = new
    return new
  end
}

-- dynArray will return an array that will act as a nested array of arrays
-- of as many elements as you want. The first assignment determines the
-- dimension of the array:
--
-- local a = dynArray()
-- a[1][2][3] = 1 --> maximum dimension of a is now 3. if you try to access a fourth dimension, it will fail.
--
-- You can pass an initial value and tables {from=n, to=m} to initialize each array dimenssion:
--
-- local a = dynArray(0, {from=1, to=10}, {from=1, to=10})
-- print(a[1][1]) --> 10. All elements from [1][1] to [10][10] got initialized to 1.
--
-- sets array[i1][i2]...[in] = initial for every index in the given ranges;
-- the inner arrays are created by __index on first access.
local function fill(array, initial, ranges, depth)
  local range = ranges[depth]
  for i = range.from, range.to do
    if depth == #ranges then
      array[i] = initial
    else
      fill(array[i], initial, ranges, depth + 1)
    end
  end
end

dynArray = function(initial, ...)
  local array = setmetatable({}, dynArrayMeta)

  if initial and select('#', ...) > 0 then
    fill(array, initial, {...}, 1)
  end

  return array
end

return dynArray
