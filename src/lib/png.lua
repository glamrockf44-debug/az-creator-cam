-- Tiny PNG writer for AZ Creator Cam.
-- Builds an RGB PNG with "stored" (uncompressed) zlib blocks, one row at a time,
-- so the work can be spread over many frames without freezing the game.

local png = {}

local CRC = {}
for n = 0, 255 do
  local c = n
  for _ = 1, 8 do
    if c & 1 == 1 then c = 0xEDB88320 ~ (c >> 1) else c = c >> 1 end
  end
  CRC[n] = c
end

local function crcString(crc, s)
  for i = 1, #s do
    crc = CRC[(crc ~ s:byte(i)) & 0xFF] ~ (crc >> 8)
  end
  return crc
end

local function u32be(n)
  return string.char((n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF)
end

local function chunk(kind, data)
  local crc = crcString(0xFFFFFFFF, kind .. data) ~ 0xFFFFFFFF
  return u32be(#data) .. kind .. data .. u32be(crc)
end

-- Starts a writer. getRow(y) must return a list of {r, g, b, r, g, b, ...} numbers
-- for row y (0 = top) with exactly width * 3 entries.
function png.writer(width, height)
  local w = {
    width = width, height = height, row = 0, done = false,
    parts = {}, crc = 0xFFFFFFFF, a = 1, b = 0,
  }
  local rowLen = width * 3 + 1
  assert(rowLen <= 65535, "image too wide")

  local ihdr = u32be(width) .. u32be(height) .. string.char(8, 2, 0, 0, 0)
  w.parts[1] = "\137PNG\r\n\26\n"
  w.parts[2] = chunk("IHDR", ihdr)
  -- IDAT length is only known at the end, so keep a slot for it.
  w.lenSlot = 3
  w.parts[3] = ""
  w.parts[4] = "IDAT"
  w.idatLen = 0
  w.crc = crcString(w.crc, "IDAT")

  local function emit(s)
    w.parts[#w.parts + 1] = s
    w.crc = crcString(w.crc, s)
    w.idatLen = w.idatLen + #s
  end
  w.emitRaw = emit
  emit("\120\1") -- zlib header, no compression

  -- Adds one row of pixels: bytes is a list of numbers (r, g, b ...).
  function w.addRow(bytes)
    local last = (w.row == height - 1) and 1 or 0
    local len = rowLen
    local nlen = len ~ 0xFFFF
    emit(string.char(last, len & 0xFF, len >> 8, nlen & 0xFF, nlen >> 8))
    -- data: filter byte 0 then the pixels
    local crc, a, b = w.crc, w.a, w.b
    crc = CRC[crc & 0xFF] ~ (crc >> 8) -- crc of the 0 filter byte
    b = b + a                         -- adler of the 0 filter byte
    local n = #bytes
    for i = 1, n do
      local v = bytes[i]
      crc = CRC[(crc ~ v) & 0xFF] ~ (crc >> 8)
      a = a + v
      b = b + a
    end
    w.a, w.b = a % 65521, b % 65521
    w.crc = crc
    local pieces = { "\0" }
    local step = 3000
    for i = 1, n, step do
      pieces[#pieces + 1] = string.char(table.unpack(bytes, i, math.min(i + step - 1, n)))
    end
    local s = table.concat(pieces)
    w.parts[#w.parts + 1] = s
    w.idatLen = w.idatLen + #s
    w.row = w.row + 1
    if w.row == height then
      emit(u32be((w.b << 16) | w.a))
      w.parts[#w.parts + 1] = u32be(w.crc ~ 0xFFFFFFFF)
      w.parts[w.lenSlot] = u32be(w.idatLen)
      w.parts[#w.parts + 1] = chunk("IEND", "")
      w.done = true
    end
  end

  function w.result()
    return table.concat(w.parts)
  end

  return w
end

return png
