-- Snapshot: copies the finished frame with WebGL, packs each pixel into one number on the
-- GPU (so Lua reads one value per pixel), then writes a PNG a few rows per frame and
-- downloads it with files.save.

local png = require("lib.png")

local capture = {}

-- WebGL 2 numbers, in case a name is missing from gl
local function K(name, value)
  local v = gl and gl[name]
  if type(v) == "number" then return v end
  return value
end

local busy = false     -- true from the request until the file is saved
local pending = false  -- true until the next render_overlay grabs the frame
local job              -- the PNG being written
local maxWidth = 1280
local onDone           -- function(ok, message)
local srcTex, srcW, srcH
local dstTex, dstW, dstH, fbo, prog, vao, locSrc, locSize

local VS = [[#version 300 es
void main() {
  vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}]]

local FS = [[#version 300 es
precision highp float;
uniform sampler2D src;
uniform vec2 outSize;
layout(location = 0) out highp uint packed;
void main() {
  vec2 uv = gl_FragCoord.xy / outSize;
  uvec3 c = uvec3(clamp(texture(src, uv).rgb, 0.0, 1.0) * 255.0 + 0.5);
  packed = (c.r << 16) | (c.g << 8) | c.b;
}]]

local FS8 = [[#version 300 es
precision highp float;
uniform sampler2D src;
uniform vec2 outSize;
layout(location = 0) out vec4 color;
void main() {
  color = vec4(texture(src, gl_FragCoord.xy / outSize).rgb, 1.0);
}]]
local prog8, locSrc8, locSize8, dst8, dst8W, dst8H

function capture.busy() return busy end

function capture.request(opts, done)
  if busy then return false, "A snapshot is already being saved." end
  if not (gl and gl.available and gl.available()) then
    return false, "WebGL is not available here, so snapshots can't be taken."
  end
  maxWidth = opts.maxWidth or 1280
  onDone = done
  busy, pending = true, true
  return true
end

-- true while the overlay should stay hidden for a clean grab
function capture.grabbingThisFrame() return pending end

local function setup()
  prog = gl.program(VS, FS)
  locSrc = gl.getUniformLocation(prog, "src")
  locSize = gl.getUniformLocation(prog, "outSize")
  vao = gl.createVertexArray()
  fbo = gl.createFramebuffer()
end

local function ensureTex(which, w, h, internal)
  if which == "src" then
    if srcTex and srcW == w and srcH == h then return end
    if srcTex then gl.deleteTexture(srcTex) end
    srcTex = gl.createTexture()
    gl.bindTexture(gl.TEXTURE_2D, srcTex)
    gl.texStorage2D(gl.TEXTURE_2D, 1, internal, w, h)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    srcW, srcH = w, h
  else
    if dstTex and dstW == w and dstH == h then return end
    if dstTex then gl.deleteTexture(dstTex) end
    dstTex = gl.createTexture()
    gl.bindTexture(gl.TEXTURE_2D, dstTex)
    gl.texStorage2D(gl.TEXTURE_2D, 1, internal, w, h)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST)
    dstW, dstH = w, h
  end
end

local function finish(ok, msg)
  busy, pending, job = false, false, nil
  if onDone then onDone(ok, msg) end
end

local function check(step)
  local e = gl.getError()
  if e ~= 0 then error("WebGL error " .. tostring(e) .. " at " .. step) end
end

local function grab(view)
  if not prog then setup() end
  for _ = 1, 8 do if gl.getError() == 0 then break end end -- clear old errors
  local W, H = view.width, view.height
  local s = math.min(1, maxWidth / W)
  local ow, oh = math.max(1, math.floor(W * s + 0.5)), math.max(1, math.floor(H * s + 0.5))

  -- 1) copy the finished frame into our own texture
  gl.activeTexture(gl.TEXTURE0)
  ensureTex("src", W, H, K("RGBA8", 0x8058))
  gl.bindTexture(gl.TEXTURE_2D, srcTex)
  gl.copyTexSubImage2D(gl.TEXTURE_2D, 0, 0, 0, 0, 0, W, H)
  do
    local e = gl.getError()
    if e ~= 0 then
      local function gp(n) local ok, v = pcall(gl.getParameter, n); return tostring(ok and v) end
      error(string.format("WebGL error %d at copy (samples=%s readfmt=%s readtype=%s)", e,
        gp(gl.SAMPLES), gp(gl.IMPLEMENTATION_COLOR_READ_FORMAT), gp(gl.IMPLEMENTATION_COLOR_READ_TYPE)))
    end
  end

  local function clearPack()
    pcall(gl.bindBuffer, K("PIXEL_PACK_BUFFER", 0x88EB), nil)
    pcall(gl.pixelStorei, K("PACK_ALIGNMENT", 0x0D05), 4)
    pcall(gl.pixelStorei, K("PACK_ROW_LENGTH", 0x0D02), 0)
    pcall(gl.pixelStorei, K("PACK_SKIP_ROWS", 0x0D03), 0)
    pcall(gl.pixelStorei, K("PACK_SKIP_PIXELS", 0x0D04), 0)
    for _ = 1, 8 do if gl.getError() == 0 then break end end
  end
  local function drawInto(tex, p, lSrc, lSize)
    gl.bindFramebuffer(gl.FRAMEBUFFER, fbo)
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, tex, 0)
    check("fbo " .. tostring(gl.checkFramebufferStatus(gl.FRAMEBUFFER)))
    gl.viewport(0, 0, ow, oh)
    gl.disable(gl.BLEND)
    gl.disable(gl.DEPTH_TEST)
    gl.disable(gl.SCISSOR_TEST)
    gl.disable(gl.CULL_FACE)
    pcall(gl.colorMask, true, true, true, true)
    gl.useProgram(p)
    gl.bindVertexArray(vao)
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D, srcTex)
    gl.uniform1i(lSrc, 0)
    gl.uniform2f(lSize, ow, oh)
    gl.drawArrays(gl.TRIANGLES, 0, 3)
    check("draw")
  end

  -- 2) shrink it and pack each pixel into one number, then read it back
  local data, mode
  if capture.mode ~= "rgba8" then
    ensureTex("dst", ow, oh, K("R32UI", 0x8236))
    drawInto(dstTex, prog, locSrc, locSize)
    clearPack()
    -- Zeus gives the pixels back as a new array
    local ok, res = pcall(gl.readPixels, 0, 0, ow, oh, K("RGBA_INTEGER", 0x8D99), K("UNSIGNED_INT", 0x1405), gl.u32(ow * oh * 4))
    local e = gl.getError()
    if ok and e == 0 and type(res) == "userdata" and res.length >= ow * oh * 4 then
      data, mode = res, "int"
    else
      mod.log("Snapshot: fast read not available here (" .. tostring(ok and e or res) .. "), using the slower way")
      capture.mode = "rgba8"
    end
  end
  if not mode then
    for _ = 1, 8 do if gl.getError() == 0 then break end end
    if not prog8 then
      prog8 = gl.program(VS, FS8)
      locSrc8 = gl.getUniformLocation(prog8, "src")
      locSize8 = gl.getUniformLocation(prog8, "outSize")
    end
    if not (dst8 and dst8W == ow and dst8H == oh) then
      if dst8 then gl.deleteTexture(dst8) end
      dst8 = gl.createTexture()
      gl.bindTexture(gl.TEXTURE_2D, dst8)
      gl.texStorage2D(gl.TEXTURE_2D, 1, K("RGBA8", 0x8058), ow, oh)
      dst8W, dst8H = ow, oh
    end
    drawInto(dst8, prog8, locSrc8, locSize8)
    clearPack()
    data = gl.readPixels(0, 0, ow, oh, K("RGBA", 0x1908), K("UNSIGNED_BYTE", 0x1401), gl.u8(ow * oh * 4))
    local e = gl.getError()
    if e == 0 and (type(data) ~= "userdata" or data.length < ow * oh * 4) then e = "no pixel data" end
    if e ~= 0 then
      gl.bindVertexArray(nil); gl.mainFramebuffer()
      error("WebGL error " .. tostring(e) .. " at read")
    end
    mode = "rgba8"
  end
  gl.bindVertexArray(nil)
  gl.mainFramebuffer()

  job = { data = data, mode = mode, w = ow, h = oh, png = png.writer(ow, oh), y = 0 }
end

on("render_overlay", function(view)
  if not pending then return end
  pending = false
  local ok, err = pcall(grab, view)
  if not ok then
    mod.warn("Snapshot failed: " .. tostring(err))
    finish(false, "Snapshot failed: " .. tostring(err))
  end
end)

-- write a few rows each frame so the game keeps running smoothly
on("frame", function()
  if not job then return end
  local j = job
  local data, w, h, writer = j.data, j.w, j.h, j.png
  local t0 = os.clock()
  while j.y < h do
    local fy = h - 1 - j.y -- GL rows start at the bottom
    local base = fy * w * 4 + 1
    local row, k = {}, 0
    if j.mode == "int" then
      for x = 0, w - 1 do
        local v = data:get(base + x * 4)
        row[k + 1] = (v >> 16) & 255
        row[k + 2] = (v >> 8) & 255
        row[k + 3] = v & 255
        k = k + 3
      end
    else
      for x = 0, w - 1 do
        local i = base + x * 4
        row[k + 1] = data:get(i)
        row[k + 2] = data:get(i + 1)
        row[k + 3] = data:get(i + 2)
        k = k + 3
      end
    end
    writer.addRow(row)
    j.y = j.y + 1
    if os.clock() - t0 > 0.012 then break end
  end
  if writer.done then
    local name = os.date("AZ-CreatorCam-%Y-%m-%d_%H-%M-%S.png")
    local bytes = writer.result()
    job = nil
    local ok, err = pcall(files.save, name, bytes, "image/png")
    if ok then
      mod.log("Snapshot saved: " .. name .. " (" .. w .. "x" .. h .. ", " .. #bytes .. " bytes)")
      finish(true, name .. " (" .. w .. "x" .. h .. ")")
    else
      finish(false, "Could not save the file: " .. tostring(err))
    end
  end
end)

function capture.progress()
  if job then return job.y / job.h end
  return nil
end

return capture
