-- Prints one JSON line per screen size for tools/ui-preview/render.js.
local UILayout = require(SHARED.UI.UILayout)
local function r(t) return string.format('{"x":%.1f,"y":%.1f,"w":%.1f,"h":%.1f}', t.x, t.y, t.w, t.h) end
local sizes = {
 {"Touch","iPhone SE",667,317},{"Touch","iPhone 14 (notch)",750,332},{"Touch","Android 800x360",800,302},
 {"Touch","iPhone 14 Pro Max",838,372},{"Touch","iPad 1024x768",1024,710},{"Touch","iPad Pro",1366,966},
 {"KeyboardMouse","800x600 window",800,542},{"KeyboardMouse","1366x768",1366,710},{"KeyboardMouse","1920x1080",1920,1022},{"KeyboardMouse","3440x1440",3440,1382},
}
local out = {}
for _, s in sizes do
  local L = UILayout.compute(s[3], s[4], s[1])
  local parts = {}
  for n, t in L.panels do table.insert(parts, '"'..n..'":'..r(t)) end
  local bparts = {}
  for n, t in L.buttons do table.insert(bparts, '"'..n..'":'..r(t)) end
  local j = "null"
  if L.joystick then j = string.format('{"zone":%s,"radius":%.1f,"knob":%.1f,"hx":%.1f,"hy":%.1f}', r(L.joystick.zone), L.joystick.radius, L.joystick.knobRadius, L.joystick.home.x, L.joystick.home.y) end
  local head = string.format('{"name":"%s","platform":"%s","w":%d,"h":%d,"scale":%.3f,"cscale":%.3f,"problems":%d,', s[2], s[1], s[3], s[4], L.scale, L.controlScale, #UILayout.validate(L))
  print("JSON" .. head .. '"panels":{' .. table.concat(parts, ",") .. '},"buttons":{' .. table.concat(bparts, ",") .. '},"joystick":' .. j .. "}")
end

