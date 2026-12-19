-- game.menuLayout: where a menu's rows are, for hit-testing the pointer (pure, no love).
--
-- Row i (1 is the first visible row; 0 and visible + 1 are the "..more.." rows above and
-- below a long list) starts at y0 + (i - 1) * rowH * separation and is rowH tall; the gap
-- between rows belongs to no row. Rows span the whole width of the screen.
local layout = {}

function layout.rowTop(i, y0, rowH, separation)
  return (i - 1) * rowH * separation + y0
end

-- is y on row i?
function layout.onRow(y, i, y0, rowH, separation)
  local top = layout.rowTop(i, y0, rowH, separation)
  return y >= top and y <= top + rowH
end

-- the row in first..last under y, or nil.
function layout.rowAt(y, y0, rowH, separation, first, last)
  for i = first, last do
    if layout.onRow(y, i, y0, rowH, separation) then return i end
  end
end

-- the rows a menu shows: offset (item index = offset + row) and how many, for count items of
-- which at most max are shown, scrolled to start (the first item shown).
function layout.visible(count, max, start)
  if count > max then return start - 1, math.min(max, count - start + 1) end
  return 0, count
end

return layout
