-- AZ Creator Cam 1.0.0 by Azrael
-- Tools for filming clips: REC overlay with a timer and countdown, clean mode,
-- letterbox bars, a thirds grid, title cards, info overlays, smooth look, FOV and
-- PNG snapshots. Press K (or type /cam) for the menu.

local capture = require("lib.capture")

local TAG = "\u{00A7}c[Creator Cam]\u{00A7}r "
local function say(msg) chat.print(TAG .. msg) end

---------------------------------------------------------------------------
-- Settings (kept in storage so they stay after the game closes)
---------------------------------------------------------------------------

local DEFAULTS = {
  countdown = true, beeps = true, blink = true, viewfinder = false,
  cleanHidesChat = true, clean = false,
  bars = false, barRatio = 1, grid = false, gridCenter = false,
  titleText = "Azrael", titleSub = "New video!", titleSecs = 4, titleColor = 1, titleBand = true,
  showFps = false, showCoords = false, clockMode = 1, showKeys = false,
  smooth = false, smoothness = 5, pan = false, panSpeed = 6,
  fov = 70, zoomFov = 30,
  shotSize = 2, shotOverlays = false,
  pauseButtons = true,
}

storage.cfg = storage.cfg or {}
local cfg = storage.cfg
for k, v in pairs(DEFAULTS) do
  if cfg[k] == nil then cfg[k] = v end
end
local function save() mod.save() end

local BAR_RATIOS = { { 2.39, "2.39:1 (movie)" }, { 2.0, "2:1" }, { 1.85, "1.85:1" } }
local CLOCKS = { "off", "real time", "game time" }
local TITLE_COLORS = {
  { "White", 255, 255, 255 }, { "Gold", 255, 200, 60 }, { "Red", 255, 85, 85 },
  { "Aqua", 85, 255, 255 }, { "Pink", 255, 140, 220 }, { "Green", 110, 240, 110 },
}
local SHOT_SIZES = { { 0, "Full size" }, { 1280, "1280 wide (thumbnail)" }, { 854, "854 wide (small)" } }

---------------------------------------------------------------------------
-- Recording state (the overlay only: the video itself is recorded by ChromeOS)
---------------------------------------------------------------------------

local rec = { on = false, start = 0, countdownEnd = nil }
local title = { start = nil, text = "", sub = "" }

local function now() return timer.time() end

local function beep(pitch)
  if cfg.beeps then pcall(sound.play, "block.note_block.pling", 0.6, pitch or 1) end
end

local countdownTimers = {}
local function cancelCountdown()
  for _, t in ipairs(countdownTimers) do t:cancel() end
  countdownTimers = {}
  rec.countdownEnd = nil
end

local function startRecNow()
  cancelCountdown()
  rec.on = true
  rec.start = now()
  mod.log("REC on")
end

local function setRec(on)
  if on == nil then on = not (rec.on or rec.countdownEnd) end
  if not on then
    cancelCountdown()
    if rec.on then
      rec.on = false
      mod.log("REC off after " .. util.formatTime(math.floor(now() - rec.start)))
    end
    return
  end
  if rec.on or rec.countdownEnd then return end
  if cfg.countdown then
    rec.countdownEnd = now() + 3
    beep(1)
    countdownTimers[#countdownTimers + 1] = timer.after(1, function() beep(1) end)
    countdownTimers[#countdownTimers + 1] = timer.after(2, function() beep(1) end)
    countdownTimers[#countdownTimers + 1] = timer.after(3, function() beep(2); startRecNow() end)
  else
    startRecNow()
  end
end

local function showTitle(text, sub)
  if text and text ~= "" then cfg.titleText = text; save() end
  title.text = cfg.titleText
  title.sub = sub or cfg.titleSub
  title.start = now()
end

---------------------------------------------------------------------------
-- Clean mode: hide the game's HUD parts
---------------------------------------------------------------------------

local CLEAN_PARTS = { "crosshair", "hotbar", "player_health", "vehicle_health", "experience_bar",
  "selected_item_name", "effects", "boss_bar", "scoreboard", "action_bar", "saving_indicator", "toasts" }

local function applyClean()
  for _, id in ipairs(CLEAN_PARTS) do
    if cfg.clean then hud.hide(id) else hud.show(id) end
  end
  if cfg.clean and cfg.cleanHidesChat then hud.hide("chat") else hud.show("chat") end
end

local function setClean(on)
  if on == nil then on = not cfg.clean end
  cfg.clean = on
  save()
  applyClean()
end
applyClean()

---------------------------------------------------------------------------
-- Snapshots
---------------------------------------------------------------------------

local shotMsg, shotMsgUntil = nil, 0

local function takeSnapshot()
  local size = SHOT_SIZES[cfg.shotSize] or SHOT_SIZES[2]
  local ok, err = capture.request({ maxWidth = (size[1] == 0) and 100000 or size[1] }, function(saved, msg)
    if saved then
      shotMsg = "Saved to Downloads: " .. msg
      ui.notify("Snapshot saved", "Look in your Downloads folder")
    else
      shotMsg = msg
      ui.notify("Snapshot", msg)
    end
    shotMsgUntil = now() + 4
  end)
  if not ok then
    shotMsg, shotMsgUntil = err, now() + 4
    ui.notify("Snapshot", err)
  end
end

local function snapshotSoon()
  -- wait for any menu to close so it is not in the picture
  if screens.current() ~= nil then screens.close() end
  timer.after(0.35, takeSnapshot)
end

---------------------------------------------------------------------------
-- Camera: FOV, smooth zoom, smooth look, slow pan
---------------------------------------------------------------------------

local function clampFov(v) return util.clamp(math.floor(v + 0.5), 30, 110) end
local fovNow = nil   -- what the mod last set
local zoomHeld = false

local function setFov(v)
  cfg.fov = clampFov(v)
  save()
  if not zoomHeld then pcall(game.setOption, "fov", cfg.fov); fovNow = cfg.fov end
end

-- Pick up the player's current FOV the first time
do
  local ok, v = pcall(game.option, "fov")
  if ok and type(v) == "number" and storage.fovSynced == nil then
    cfg.fov = clampFov(v); storage.fovSynced = true
  end
end

local function angleDiff(a, b)
  local d = (a - b) % 360
  if d > 180 then d = d - 360 end
  return d
end

local look = nil -- { ty, tp, cy, cp, ly, lp }
local function resetLook() look = nil end

local function setSmooth(on)
  if on == nil then on = not cfg.smooth end
  cfg.smooth = on; save(); resetLook()
end
local function setPan(on)
  if on == nil then on = not cfg.pan end
  cfg.pan = on; save(); resetLook()
end

on("frame", function(dt)
  dt = math.min(dt or 0.016, 0.25)

  -- smooth zoom
  local wantFov = zoomHeld and clampFov(cfg.zoomFov) or cfg.fov
  if fovNow and fovNow ~= wantFov then
    local step = math.max(1, math.floor(math.abs(wantFov - fovNow) * math.min(1, dt * 8) + 0.5))
    if wantFov > fovNow then fovNow = math.min(wantFov, fovNow + step) else fovNow = math.max(wantFov, fovNow - step) end
    pcall(game.setOption, "fov", fovNow)
  end

  -- smooth look and slow pan
  if not (cfg.smooth or cfg.pan) or not player.exists() or screens.current() ~= nil then
    look = nil
    return
  end
  local y, p = player.yaw(), player.pitch()
  if not look then
    look = { ty = y, tp = p, cy = y, cp = p, ly = y, lp = p }
  else
    look.ty = look.ty + angleDiff(y, look.ly)
    look.tp = util.clamp(look.tp + (p - look.lp), -90, 90)
  end
  if cfg.pan then look.ty = look.ty + cfg.panSpeed * dt end
  if cfg.smooth then
    -- smoothness 1 = quick, 10 = very floaty
    local rate = 22 / (cfg.smoothness * cfg.smoothness * 0.35 + 1)
    local k = 1 - math.exp(-dt * rate)
    look.cy = look.cy + (look.ty - look.cy) * k
    look.cp = look.cp + (look.tp - look.cp) * k
  else
    look.cy, look.cp = look.ty, look.tp
  end
  if math.abs(look.cy - y) > 0.0001 or math.abs(look.cp - p) > 0.0001 then
    player.setRotation(look.cy, look.cp)
  end
  look.ly, look.lp = look.cy, look.cp
end)

---------------------------------------------------------------------------
-- Drawing on the HUD
---------------------------------------------------------------------------

local function drawBars(ctx)
  local W, H = ctx.width, ctx.height
  local ratio = (BAR_RATIOS[cfg.barRatio] or BAR_RATIOS[1])[1]
  local bar = math.floor((H - W / ratio) / 2)
  if bar < 2 then bar = math.floor(H * 0.08) end
  ctx:rect(0, 0, W, bar, "#FF000000")
  ctx:rect(0, H - bar, W, bar, "#FF000000")
  return bar
end

local function drawGrid(ctx, top, bottom)
  local W = ctx.width
  local h = bottom - top
  local c = "#66FFFFFF"
  for i = 1, 2 do
    local x = math.floor(W * i / 3)
    ctx:rect(x, top, 1, h, c)
    local y = top + math.floor(h * i / 3)
    ctx:rect(0, y, W, 1, c)
  end
  if cfg.gridCenter then
    local cx, cy = math.floor(W / 2), top + math.floor(h / 2)
    ctx:rect(cx - 4, cy, 9, 1, c)
    ctx:rect(cx, cy - 4, 1, 9, c)
  end
end

local function drawViewfinder(ctx, top, bottom)
  local W = ctx.width
  local m, L, c = 6, 14, "#CCFFFFFF"
  local x1, y1, x2, y2 = m, top + m, W - m - 1, bottom - m - 1
  ctx:rect(x1, y1, L, 1, c); ctx:rect(x1, y1, 1, L, c)
  ctx:rect(x2 - L + 1, y1, L, 1, c); ctx:rect(x2, y1, 1, L, c)
  ctx:rect(x1, y2, L, 1, c); ctx:rect(x1, y2 - L + 1, 1, L, c)
  ctx:rect(x2 - L + 1, y2, L, 1, c); ctx:rect(x2, y2 - L + 1, 1, L, c)
end

local function drawRec(ctx, top)
  local t = now()
  local x, y = 10, top + 16
  local secs = math.floor(t - rec.start)
  local blinkOn = (not cfg.blink) or (math.floor((t - rec.start) * 2) % 2 == 0)
  local stamp = string.format("%02d:%02d", math.floor(secs / 60) % 100, secs % 60)
  ctx:rect(x - 3, y - 3, 39 + ctx:textWidth(stamp), 15, "#70000000")
  if blinkOn then ctx:circle(x + 4, y + 4, 4, "#FFFF2020", true) end
  ctx:circle(x + 4, y + 4, 4, "#FFFF2020", false)
  ctx:text("REC", x + 12, y, "#FFFFFFFF")
  ctx:text(stamp, x + 34, y, "#FFFFFFFF")
end

local function drawCountdown(ctx)
  local left = rec.countdownEnd - now()
  if left <= 0 then return end
  local n = math.ceil(left)
  local frac = left - math.floor(left) -- 1 -> 0 within each second
  local sc = 4 + 3 * frac
  local a = math.floor(255 * math.min(1, 0.45 + frac * 2))
  ctx:push()
  ctx:translate(ctx.width / 2, ctx.height / 2 - 4 * sc)
  ctx:scale(sc)
  ctx:centeredText(tostring(n), 0, 0, util.color(255, 70, 70, a))
  ctx:pop()
  ctx:centeredText("Get ready...", ctx.width / 2, ctx.height / 2 + 30, "#FFFFFFFF")
end

local function drawTitle(ctx)
  if not title.start then return end
  local t = now() - title.start
  local hold = cfg.titleSecs
  local fadeIn, fadeOut = 0.6, 0.8
  if t > fadeIn + hold + fadeOut then title.start = nil; return end
  local a
  if t < fadeIn then a = t / fadeIn
  elseif t < fadeIn + hold then a = 1
  else a = 1 - (t - fadeIn - hold) / fadeOut end
  a = util.clamp(a, 0, 1)
  local col = TITLE_COLORS[cfg.titleColor] or TITLE_COLORS[1]
  local alpha = math.floor(255 * a)
  if alpha < 8 then return end
  local W, H = ctx.width, ctx.height
  local text = title.text or ""
  local sc = 4
  local tw = ctx:textWidth(text)
  if tw * sc > W - 20 then sc = math.max(1.5, (W - 20) / math.max(1, tw)) end
  local cy = math.floor(H * 0.42)
  if cfg.titleBand then
    local bandH = math.floor(9 * sc + 30)
    ctx:rect(0, cy - math.floor(bandH / 2), W, bandH, util.color(0, 0, 0, math.floor(140 * a)))
  end
  -- slide up a little while fading in
  local slide = (1 - math.min(1, t / fadeIn)) * 10
  ctx:push()
  ctx:translate(W / 2, cy - 4.5 * sc - 6 + slide)
  ctx:scale(sc)
  ctx:centeredText(text, 0, 0, util.color(col[2], col[3], col[4], alpha))
  ctx:pop()
  if title.sub and title.sub ~= "" then
    ctx:push()
    ctx:translate(W / 2, cy + 4.5 * sc - 2 + slide)
    ctx:scale(1.5)
    ctx:centeredText(title.sub, 0, 0, util.color(235, 235, 235, alpha))
    ctx:pop()
  end
end

local function clockText()
  if cfg.clockMode == 2 then
    local s = os.date("%I:%M %p")
    return (s:gsub("^0", ""))
  elseif cfg.clockMode == 3 and world.exists() then
    local tod = world.timeOfDay()
    local h = (math.floor(tod / 1000) + 6) % 24
    local m = math.floor((tod % 1000) * 60 / 1000)
    return string.format("Day %d  %02d:%02d", world.day(), h, m)
  end
end

local function drawInfo(ctx, top, bottom)
  local lines = {}
  if cfg.showFps then lines[#lines + 1] = game.fps() .. " FPS" end
  if cfg.showCoords and player.exists() then
    local x, y, z = player.pos()
    lines[#lines + 1] = string.format("XYZ %.1f %.1f %.1f", x, y, z)
    lines[#lines + 1] = "Facing " .. player.facing()
  end
  local ck = clockText()
  if ck then lines[#lines + 1] = ck end
  if #lines == 0 then return end
  local W = ctx.width
  local wmax = 0
  for _, l in ipairs(lines) do wmax = math.max(wmax, ctx:textWidth(l)) end
  local x = W - wmax - 8
  local y = top + 28 -- leaves room for the game's own TPS counter
  ctx:rect(x - 3, y - 2, wmax + 6, #lines * 10 + 3, "#70000000")
  for i, l in ipairs(lines) do ctx:text(l, x, y + (i - 1) * 10, "#FFFFFFFF") end
end

local function keyBox(ctx, x, y, w, label, down)
  ctx:rect(x, y, w, 14, down and "#C0FFFFFF" or "#70000000")
  ctx:outline(x, y, w, 14, "#90FFFFFF")
  ctx:centeredText(label, x + w / 2, y + 3, down and "#FF000000" or "#FFFFFFFF")
end

local function drawKeys(ctx, bottom)
  local W = ctx.width
  local s = 16
  local x0 = W - 3 * s - 10
  local y0 = bottom - 4 * s - 10
  keyBox(ctx, x0 + s, y0, s - 2, "W", keys.isDown("w"))
  keyBox(ctx, x0, y0 + s, s - 2, "A", keys.isDown("a"))
  keyBox(ctx, x0 + s, y0 + s, s - 2, "S", keys.isDown("s"))
  keyBox(ctx, x0 + 2 * s, y0 + s, s - 2, "D", keys.isDown("d"))
  keyBox(ctx, x0, y0 + 2 * s, s * 3 - 2, "Space", keys.isDown("space"))
  keyBox(ctx, x0, y0 + 3 * s, s * 3 / 2 - 2, "L", mouse.isDown("left"))
  keyBox(ctx, x0 + s * 3 / 2, y0 + 3 * s, s * 3 / 2 - 2, "R", mouse.isDown("right"))
end

hud.add("creator_cam", function(ctx)
  if capture.grabbingThisFrame() and not cfg.shotOverlays then return end
  local H = ctx.height
  local top, bottom = 0, H
  if cfg.bars then
    local b = drawBars(ctx)
    top, bottom = b, H - b
  end
  if cfg.grid then drawGrid(ctx, top, bottom) end
  if cfg.viewfinder and (rec.on or rec.countdownEnd) then drawViewfinder(ctx, top, bottom) end
  drawInfo(ctx, top, bottom)
  if cfg.showKeys then drawKeys(ctx, bottom) end
  if rec.on then drawRec(ctx, top) end
  if rec.countdownEnd then drawCountdown(ctx) end
  drawTitle(ctx)
  if shotMsg and now() < shotMsgUntil and not capture.grabbingThisFrame() then
    ctx:centeredText(shotMsg, ctx.width / 2, bottom - 30, "#FFFFFF55")
  end
  local p = capture.progress()
  if p then ctx:centeredText(string.format("Saving snapshot... %d%%", math.floor(p * 100)), ctx.width / 2, bottom - 30, "#FFFFFF55") end
end)

---------------------------------------------------------------------------
-- The menu (big buttons, works with taps)
---------------------------------------------------------------------------

local tab = "record"
local HELP = {
  "Keys: K menu, F8 REC, F9 clean mode, F7 smooth look,",
  "F6 snapshot, hold Z to zoom. Change keys in Mods >",
  "AZ Creator Cam > Settings. On a Chromebook, F-keys are",
  "Search + a number key (F8 = Search + 8).",
  "",
  "RECORD VIDEO: mods can't record video, so use the",
  "Chromebook screen recorder: press Ctrl + Shift +",
  "Show windows, pick the video (Screen record) option,",
  "then start. Tap the red stop button on the shelf to",
  "finish. The video goes to your Downloads folder.",
  "The REC dot and timer are only a look for your clip.",
  "",
  "Not possible from a mod: changing F5 view, hiding",
  "your hand (press F1 for that), tapping the HUD.",
  "Touch: open the pause menu for REC and Cam buttons.",
}

local menu
menu = ui.screen({
  title = "AZ Creator Cam",
  pause = false,
  init = function(s)
    local W, H = s.width, s.height
    local cx = math.floor(W / 2)
    local tabs = { { "record", "Record" }, { "look", "Look" }, { "info", "Info" }, { "camera", "Camera" }, { "help", "Help" } }
    local tw = math.min(70, math.floor((W - 20) / #tabs) - 2)
    local tx = cx - math.floor(#tabs * (tw + 2) / 2)
    for i, t in ipairs(tabs) do
      s:button({ text = (tab == t[1]) and ("> " .. t[2] .. " <") or t[2],
        x = tx + (i - 1) * (tw + 2), y = 18, width = tw, height = 20,
        onClick = function() tab = t[1]; s:rebuild() end })
    end
    local colW = math.min(160, math.floor((W - 24) / 2))
    local lx, rx = cx - colW - 4, cx + 4
    local top, row = 44, 23
    local function tog(x, r, label, key, after)
      s:toggle({ label = label, value = cfg[key], x = x, y = top + row * r, width = colW, height = 20,
        onChange = function(v) cfg[key] = v; save(); if after then after(v) end end })
    end
    local function btn(x, r, text, fn, tip)
      return s:button({ text = text, x = x, y = top + row * r, width = colW, height = 20, tooltip = tip, onClick = fn })
    end
    local function slider(x, r, label, key, min, max, step, fmt, after)
      s:slider({ label = label, min = min, max = max, step = step, value = cfg[key],
        x = x, y = top + row * r, width = colW, height = 20,
        format = function(v) return fmt(v) end,
        onChange = function(v) cfg[key] = v; if after then after(v) end end })
    end

    if tab == "record" then
      local recording = rec.on or rec.countdownEnd
      btn(lx, 0, recording and "Stop REC (F8)" or "Start REC (F8)", function()
        local starting = not recording
        if starting then s:close() end
        setRec(starting)
        if not starting then s:rebuild() end
      end, "Shows the red REC dot and timer")
      tog(lx, 1, "3-2-1 countdown", "countdown")
      tog(lx, 2, "Countdown beeps", "beeps")
      tog(lx, 3, "Blinking dot", "blink")
      tog(lx, 4, "Camera corners", "viewfinder")
      btn(rx, 0, "Take snapshot (F6)", function() snapshotSoon() end, "Saves a PNG to your Downloads")
      btn(rx, 1, "Size: " .. (SHOT_SIZES[cfg.shotSize] or SHOT_SIZES[2])[2], function()
        cfg.shotSize = cfg.shotSize % #SHOT_SIZES + 1; save(); s:rebuild() end)
      tog(rx, 2, "Snapshot shows overlays", "shotOverlays")
      tog(rx, 3, "REC buttons in pause menu", "pauseButtons")
      s:label({ text = "Video: Ctrl+Shift+Show windows", x = rx, y = top + row * 4 + 2, color = "#FFFF88" })
      s:label({ text = "(see Help)", x = rx, y = top + row * 4 + 12, color = "#AAAAAA" })

    elseif tab == "look" then
      tog(lx, 0, "Clean mode (F9)", "clean", function() applyClean() end)
      tog(lx, 1, "Clean mode hides chat", "cleanHidesChat", function() applyClean() end)
      tog(lx, 2, "Letterbox bars", "bars")
      btn(lx, 3, "Bars: " .. (BAR_RATIOS[cfg.barRatio] or BAR_RATIOS[1])[2], function()
        cfg.barRatio = cfg.barRatio % #BAR_RATIOS + 1; save(); s:rebuild() end)
      tog(lx, 4, "Thirds grid", "grid")
      tog(lx, 5, "Grid center mark", "gridCenter")
      s:textField({ value = cfg.titleText, hint = "Title (channel name)", maxLength = 32, tooltip = "Big title text",
        x = rx, y = top, width = colW, height = 20,
        onChange = function(t) cfg.titleText = t end })
      s:textField({ value = cfg.titleSub, hint = "Small line under it", maxLength = 48, tooltip = "Small line under the title",
        x = rx, y = top + row, width = colW, height = 20,
        onChange = function(t) cfg.titleSub = t end })
      slider(rx, 2, "Seconds", "titleSecs", 1, 10, 0.5, function(v) return string.format("Title time: %.1fs", v) end)
      btn(rx, 3, "Color: " .. (TITLE_COLORS[cfg.titleColor] or TITLE_COLORS[1])[1], function()
        cfg.titleColor = cfg.titleColor % #TITLE_COLORS + 1; save(); s:rebuild() end)
      tog(rx, 4, "Dark band behind title", "titleBand")
      btn(rx, 5, "Show title card", function() save(); s:close(); showTitle() end)

    elseif tab == "info" then
      tog(lx, 0, "FPS", "showFps")
      tog(lx, 1, "Coordinates", "showCoords")
      btn(lx, 2, "Clock: " .. CLOCKS[cfg.clockMode], function()
        cfg.clockMode = cfg.clockMode % #CLOCKS + 1; save(); s:rebuild() end)
      tog(lx, 3, "Keystrokes (WASD)", "showKeys")
      s:label({ text = "These show at the top right,", x = rx, y = top + 4, color = "#AAAAAA" })
      s:label({ text = "keystrokes at the bottom right.", x = rx, y = top + 14, color = "#AAAAAA" })

    elseif tab == "camera" then
      tog(lx, 0, "Smooth look (F7)", "smooth", function() resetLook() end)
      slider(lx, 1, "Smoothness", "smoothness", 1, 10, 1, function(v) return "Smoothness: " .. math.floor(v) end)
      tog(lx, 2, "Slow pan", "pan", function() resetLook() end)
      slider(lx, 3, "Pan speed", "panSpeed", -30, 30, 1, function(v) return string.format("Pan speed: %d/s", math.floor(v)) end)
      slider(rx, 0, "FOV", "fov", 30, 110, 1, function(v) return "FOV: " .. math.floor(v) end,
        function(v) setFov(v) end)
      slider(rx, 1, "Zoom FOV", "zoomFov", 30, 70, 1, function(v) return "Zoom (hold Z): " .. math.floor(v) end)
      btn(rx, 2, "Reset FOV to 70", function() setFov(70); s:rebuild() end)
      s:label({ text = "Third person: press F5 yourself.", x = lx, y = top + row * 4 + 4, color = "#AAAAAA" })
      s:label({ text = "Mods can't switch the view.", x = lx, y = top + row * 4 + 14, color = "#AAAAAA" })

    elseif tab == "help" then
      for i, t in ipairs(HELP) do
        s:label({ text = t, x = cx - 150, y = top - 2 + (i - 1) * 10,
          color = (i >= 6 and i <= 11) and "#FFFF88" or ((i >= 13) and "#AAAAAA" or "white") })
      end
    end

    if tab == "help" then
      s:button({ text = "Change keys", x = cx - 154, y = H - 24, width = 150, height = 20,
        tooltip = "Opens this mod's settings, where every key can be changed",
        onClick = function() settings.open() end })
      s:button({ text = "Done", x = cx + 4, y = H - 24, width = 150, height = 20,
        onClick = function() s:close() end })
    else
      s:button({ text = "Done", x = cx - 75, y = H - 24, width = 150, height = 20,
        onClick = function() s:close() end })
    end
  end,
  onClose = function() save() end,
})

local function openMenu() ui.open(menu) end

---------------------------------------------------------------------------
-- Keys, pause-menu buttons, /cam command
---------------------------------------------------------------------------

local function inGame() return screens.current() == nil end

keys.bind({ id = "menu", label = "Open Creator Cam menu", default = "k",
  onPress = function() if inGame() then openMenu() end end })
keys.bind({ id = "rec", label = "Start / stop REC", default = "f8",
  onPress = function() setRec() end })
keys.bind({ id = "clean", label = "Clean mode on / off", default = "f9",
  onPress = function() setClean() end })
keys.bind({ id = "smooth", label = "Smooth look on / off", default = "f7",
  onPress = function() setSmooth(); ui.notify("Smooth look", cfg.smooth and "On" or "Off") end })
keys.bind({ id = "snapshot", label = "Take a snapshot (PNG)", default = "f6",
  onPress = function() if inGame() then takeSnapshot() end end })
keys.bind({ id = "zoom", label = "Hold to zoom", default = "z",
  onPress = function()
    if not inGame() or zoomHeld then return end
    local ok, v = pcall(game.option, "fov")
    if ok and type(v) == "number" and (fovNow == nil or fovNow == cfg.fov) then cfg.fov = clampFov(v) end
    fovNow = (ok and type(v) == "number") and clampFov(v) or cfg.fov
    zoomHeld = true
  end,
  onRelease = function() zoomHeld = false end })

settings.button("openMenu", { label = "Open the Creator Cam menu", onClick = openMenu })

-- Tappable buttons on the pause menu, for touch screens
on("screen_init", function(screen)
  if screen.id ~= "pause" or not cfg.pauseButtons then return end
  local W = screen.width or game.width()
  local recording = rec.on or rec.countdownEnd
  screen:button({ text = recording and "Stop REC" or "Start REC", x = W - 94, y = 36, width = 90, height = 20,
    tooltip = "Creator Cam REC overlay",
    onClick = function()
      local starting = not recording
      screens.close()
      timer.after(0.15, function() setRec(starting) end)
    end })
  screen:button({ text = "Creator Cam", x = W - 94, y = 60, width = 90, height = 20,
    onClick = function() timer.after(0.05, openMenu) end })
  screen:button({ text = cfg.clean and "Clean: ON" or "Clean: OFF", x = W - 94, y = 84, width = 90, height = 20,
    onClick = function() setClean(); screens.close() end })
end)

local function onOff(word, current)
  word = (word or ""):lower()
  if word == "on" then return true elseif word == "off" then return false end
  return not current
end

commands.register("cam", function(args, raw)
  local a = (args[1] or ""):lower()
  local rest = util.trim((raw or ""):sub(#(args[1] or "") + 2))
  if a == "" or a == "menu" then
    timer.after(0.1, openMenu)
  elseif a == "rec" then
    local w = (args[2] or ""):lower()
    local want = (w == "on") or (w ~= "off" and not (rec.on or rec.countdownEnd))
    if w == "now" then cancelCountdown(); startRecNow(); return end
    setRec(want)
    say(want and (cfg.countdown and "REC in 3..." or "REC on") or "REC off")
  elseif a == "clean" then
    setClean(onOff(args[2], cfg.clean)); say("Clean mode " .. (cfg.clean and "on" or "off"))
  elseif a == "bars" then
    cfg.bars = onOff(args[2], cfg.bars); save(); say("Letterbox " .. (cfg.bars and "on" or "off"))
  elseif a == "grid" then
    cfg.grid = onOff(args[2], cfg.grid); save(); say("Grid " .. (cfg.grid and "on" or "off"))
  elseif a == "title" then
    showTitle(rest)
  elseif a == "sub" then
    cfg.titleSub = rest; save(); say("Subtitle set to: " .. (rest ~= "" and rest or "(none)"))
  elseif a == "countdown" then
    cfg.countdown = onOff(args[2], cfg.countdown); save(); say("Countdown " .. (cfg.countdown and "on" or "off"))
  elseif a == "shot" or a == "snapshot" then
    timer.after(0.25, takeSnapshot)
  elseif a == "fov" then
    local v = tonumber(args[2])
    if v then setFov(v); say("FOV " .. cfg.fov) else say("Use: /cam fov <30-110>") end
  elseif a == "smooth" then
    setSmooth(onOff(args[2], cfg.smooth)); say("Smooth look " .. (cfg.smooth and "on" or "off"))
  elseif a == "pan" then
    local v = tonumber(args[2])
    if v then cfg.panSpeed = util.clamp(v, -30, 30); setPan(true)
    else setPan(onOff(args[2], cfg.pan)) end
    say("Slow pan " .. (cfg.pan and ("on, " .. cfg.panSpeed .. " degrees/s") or "off"))
  elseif a == "info" then
    local on_ = onOff(args[2], not (cfg.showFps and cfg.showCoords))
    cfg.showFps, cfg.showCoords, cfg.showKeys = on_, on_, on_
    cfg.clockMode = on_ and 2 or 1
    save(); say("Info overlays " .. (on_ and "on" or "off"))
  elseif a == "status" then
    say(string.format("REC %s, clean %s, bars %s, grid %s, smooth %s, pan %s, FOV %d",
      rec.on and "on" or "off", tostring(cfg.clean), tostring(cfg.bars), tostring(cfg.grid),
      tostring(cfg.smooth), tostring(cfg.pan), cfg.fov))
  else
    say("/cam, /cam rec [on|off|now], /cam clean, /cam bars, /cam grid, /cam title <text>, /cam sub <text>, /cam countdown, /cam shot, /cam fov <n>, /cam smooth, /cam pan [speed], /cam info, /cam status")
  end
end, "AZ Creator Cam: REC overlay, clean mode, title cards and more")

---------------------------------------------------------------------------

local function hello()
  say("Press \u{00A7}eK\u{00A7}r (or /cam) for the menu, \u{00A7}eF8\u{00A7}r for REC. Video: Ctrl+Shift+Show windows.")
end
on("world_join", function()
  rec.on = false; cancelCountdown()
  timer.after(2, hello)
end)
on("world_leave", function() rec.on = false; cancelCountdown(); resetLook() end)
if player.exists() then hello() end

on("unload", function()
  if fovNow and fovNow ~= cfg.fov then pcall(game.setOption, "fov", cfg.fov) end
  mod.save()
end)

mod.log("AZ Creator Cam " .. mod.version .. " loaded on game " .. tostring(mod.minecraft))
