--[[--
Framebuffer driver for the Samsung E60 e-reader ("s3c_epd" fb driver).

Unofficial port, written against koreader-base 6e4bc81a (KOReader v2026.07.1).

Hardware facts (measured on the device):
  * /dev/fb0 "s3c_epd": 600x800, 4bpp packed, line_length 300, smem_len 240000.
  * byte 0x00 = black, 0xFF = white  -> same polarity as KOReader's BB4 (no invert).
  * Refresh: ioctl 0x4004405a with a pointer to struct s3c_epd_control_data_t (24 bytes).
    The driver copies the requested region from the mmap'ed fb memory.

NIBBLE ORDER
  KOReader's BB4 stores the pixel with EVEN x in the HIGH nibble (bits 7..4) and
  the ODD x pixel in the LOW nibble. If test_e60.lua shows a clean diagonal, the
  device uses the same order: keep NIBBLE_SWAP = false (direct rendering in the fb).
  If the diagonal looks doubled/zig-zag, set NIBBLE_SWAP = true (or export
  KO_E60_NIBBLE_SWAP=1): KOReader then renders into a RAM shadow BB4, and every
  refresh copies the refreshed rectangle to the real fb with both nibbles of each
  byte swapped (256-entry LUT), right before the ioctl. Costs 240 KB of RAM and
  a few ms per full refresh.
--]]

local ffi = require("ffi")
local bit = require("bit")
local BB = require("ffi/blitbuffer")
local LinuxFB = require("ffi/framebuffer_linux")
require("ffi/posix_h")
local C = ffi.C

-- ============================ CONFIGURATION ============================
-- false = KOReader native BB4 order (even x = high nibble). See header.
local NIBBLE_SWAP = false
if os.getenv("KO_E60_NIBBLE_SWAP") == "1" then NIBBLE_SWAP = true end

-- Horizontal alignment (in pixels) of refresh rectangles. Must be even (2 px = 1 byte)
-- because of 4bpp packing; 8 px is a conservative default.
local X_ALIGN = 8

-- erase_flag per update type. Only {type=0, erase_flag=1} is verified on the device.
-- Test the others with: ./luajit /home/E60/test_e60.lua <type> <erase_flag>
local ERASE_FLAG = {
    [0] = 1, -- eFULL
    [1] = 0, -- ePART
    [2] = 0, -- ePART_SMOOTH
    [3] = 0, -- ePART_FASTEST
    [4] = 1, -- ePART_CLEAR
}
-- =======================================================================

ffi.cdef[[
struct s3c_epd_control_data_t {
    uint16_t x, y, data_x, data_y, dfmt, width, height;
    uint8_t erase_flag, buf_index, async_mtd, overlap_check, update_only;
    int type;
};
]]
assert(ffi.sizeof("struct s3c_epd_control_data_t") == 24, "s3c_epd: unexpected struct size")

local FBIO_EPD_LD_UPD_ONE_GO = 0x4004405a
local DFMT_4BPP = 2
local eFULL, ePART, ePART_SMOOTH, ePART_FASTEST, ePART_CLEAR = 0, 1, 2, 3, 4 -- luacheck: ignore

local swap_lut = ffi.new("uint8_t[256]")
for i = 0, 255 do
    swap_lut[i] = bit.bor(bit.lshift(bit.band(i, 0x0F), 4), bit.rshift(i, 4))
end

local framebuffer = {
    _hw_bb = nil, -- real (mmap'ed) bb when NIBBLE_SWAP is on; self.bb is then the shadow
    _upd = nil,
}

function framebuffer:reinit()
    -- NOTE: LinuxFB.reinit starts with self:close(true), i.e., our close below.
    LinuxFB.reinit(self)
    if NIBBLE_SWAP then
        self._hw_bb = self.bb
        self.bb = BB.new(self._vinfo.xres, self._vinfo.yres, BB.TYPE_BB4)
        self.bb:fill(BB.COLOR_WHITE)
        self.debug("s3c_epd: NIBBLE_SWAP on, rendering into a shadow BB4")
    end
end

function framebuffer:close(reinit)
    if self._hw_bb then
        if self.bb then self.bb:free() end
        self.bb = self._hw_bb
        self._hw_bb = nil
    end
    LinuxFB.close(self, reinit)
end

-- Copy a physical rect from the shadow BB to the fb, swapping nibbles.
local function syncShadow(fb, x, y, w, h)
    local src = ffi.cast("uint8_t *", fb.bb.data)
    local dst = ffi.cast("uint8_t *", fb.data)
    local sstride = tonumber(fb.bb.stride)
    local dstride = tonumber(fb._finfo.line_length)
    local bx = bit.rshift(x, 1)
    local nb = bit.rshift(w + 1, 1)
    for row = y, y + h - 1 do
        local s = src + row * sstride + bx
        local d = dst + row * dstride + bx
        for i = 0, nb - 1 do
            d[i] = swap_lut[s[i]]
        end
    end
end

local function epd_update(fb, typ, x, y, w, h)
    -- Logical (possibly SW-rotated) rect -> bounded -> physical rect
    x, y, w, h = fb.bb:getBoundedRect(x, y, w, h)
    x, y, w, h = fb.bb:getPhysicalRect(x, y, w, h)
    -- Horizontal alignment in physical space (4bpp packing)
    local x2 = x + w
    x = x - (x % X_ALIGN)
    x2 = x2 + ((X_ALIGN - x2 % X_ALIGN) % X_ALIGN)
    local max_w, max_h = tonumber(fb._vinfo.xres), tonumber(fb._vinfo.yres)
    if x2 > max_w then x2 = max_w end
    if y + h > max_h then h = max_h - y end
    w = x2 - x
    if w <= 0 or h <= 0 then return end

    if fb._hw_bb then
        syncShadow(fb, x, y, w, h)
    end

    if not fb._upd then
        fb._upd = ffi.new("struct s3c_epd_control_data_t[1]")
    end
    local d = fb._upd[0]
    d.x, d.y, d.data_x, d.data_y = x, y, x, y
    d.width, d.height = w, h
    d.dfmt = DFMT_4BPP
    d.erase_flag = ERASE_FLAG[typ] or 0
    d.buf_index, d.async_mtd, d.overlap_check, d.update_only = 0, 0, 0, 0
    d.type = typ
    local ret = C.ioctl(fb.fd, FBIO_EPD_LD_UPD_ONE_GO, fb._upd)
    if ret ~= 0 then
        fb.debug("s3c_epd: ioctl failed", ret, ffi.errno(), "type", typ, "rect", x, y, w, h)
    end
end

-- Signatures: refresh*Imp(x, y, w, h, dither) (dither ignored, no HW dithering).
function framebuffer:refreshFullImp(x, y, w, h)         epd_update(self, eFULL,        x, y, w, h) end
function framebuffer:refreshFlashPartialImp(x, y, w, h) epd_update(self, ePART_CLEAR,  x, y, w, h) end
function framebuffer:refreshFlashUIImp(x, y, w, h)      epd_update(self, ePART_CLEAR,  x, y, w, h) end
function framebuffer:refreshPartialImp(x, y, w, h)      epd_update(self, ePART,        x, y, w, h) end
function framebuffer:refreshUIImp(x, y, w, h)           epd_update(self, ePART,        x, y, w, h) end
function framebuffer:refreshFastImp(x, y, w, h)         epd_update(self, ePART_SMOOTH, x, y, w, h) end
function framebuffer:refreshA2Imp(x, y, w, h)           epd_update(self, ePART_SMOOTH, x, y, w, h) end
-- refreshNoMergePartialImp / refreshNoMergeUIImp fall back to Partial/UI (base class).
-- ePART_FASTEST (async) is deliberately unused. refreshWaitForLastImp stays a NOP
-- (async_mtd = 0: the ioctl is treated as synchronous).

return LinuxFB:extend(framebuffer)
