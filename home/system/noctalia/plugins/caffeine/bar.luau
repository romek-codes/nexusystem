-- Same icons as the notifications: a cup while suspend & screen lock are off (caffeine,
-- highlighted), a crossed-out cup while they're on (dimmed). Click toggles.
local function render(result)
  local off = tostring(result.stdout or ""):match("1") ~= nil
  barWidget.setVisible(true)
  barWidget.setText("")
  if off then
    barWidget.setGlyph("coffee")
    barWidget.setGlyphColor("primary")
    barWidget.setTooltip("Suspend & screen lock are off. Click to turn them on.")
  else
    barWidget.setGlyph("coffee-off")
    barWidget.setGlyphColor("on_surface_variant")
    barWidget.setTooltip("Suspend & screen lock are on. Click to turn them off.")
  end
end

function update()
  noctalia.runAsync("suspend-and-screen-lock-status", render, 1000)
end

function onClick()
  noctalia.runAsync("suspend-and-screen-lock", function()
    update()
  end, 3000)
end

noctalia.setUpdateInterval(3000)
update()
