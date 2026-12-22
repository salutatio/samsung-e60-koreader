--[[--
Samsung E60 (unofficial port, KOReader v2026.07.1, kindle-legacy package).

Selected by frontend/device.lua when the KO_E60 environment variable is set
(see /home/E60/lancer_koreader.sh). The Samsung UI (MainApp) MUST be stopped first.

Stylus: the launcher runs /home/E60/tsp2ev --fifo /tmp/e60_tsp.fifo, which turns the
Hanwang digitizer (/dev/ttySAC2 + /dev/input/s5p_tsp) into single-touch input_event
records (EV_ABS ABS_X 0..599, ABS_Y 0..799, ABS_PRESSURE 0..1023, SYN_REPORT;
CLOCK_MONOTONIC timestamps). Coordinates are already in native framebuffer space
(portrait 600x800, x right, y down): no swap/mirror/scale hook is needed, and
GestureDetector handles software rotation itself. If the FIFO is missing, KOReader
runs with the buttons only (isTouchDevice is then turned off).
--]]

local Generic = require("device/generic/device")
local bit = require("bit")
local ffi = require("ffi")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local C = ffi.C
require("ffi/posix_h")

local function yes() return true end
local function no() return false end

local TSP_FIFO = "/tmp/e60_tsp.fifo"

local SamsungE60 = Generic:extend{
    model = "SamsungE60",
    display_dpi = 167, -- 6" 600x800
    home_dir = "/home",
    isTouchDevice = yes, -- stylus via tsp2ev (reset to no in init if the FIFO is missing)
    hasMultitouch = no,  -- single pen, legacy single-touch protocol
    hasKeys = yes,
    hasDPad = yes,
    useDPadAsActionKeys = yes,
    hasKeyboard = no,
    hasFrontlight = no,
    hasBattery = no, -- no /sys/class/power_supply: avoid bogus 0 % / low battery warnings
    hasWifiToggle = no,
    hasSeamlessWifiToggle = no,
    hasOTAUpdates = no,
    canHWInvert = no,
    canHWDither = no,
    canModifyFBInfo = no,
    canUseCBB = no, -- 4bpp: the C blitbuffer has no BB4 support
    canUseWAL = no, -- RFS/vfat, old kernel: no reliable mmap'ed I/O for SQLite WAL
    canRestart = yes,
    canSuspend = no,
    canStandby = no,
    canReboot = no,
    canPowerOff = no,
    supportsScreensaver = no,
}

-- Open the tsp2ev FIFO. Returns the fd, or nil.
-- O_RDWR (not O_RDONLY): we count as a writer too, so read() never returns 0 (EOF)
-- when tsp2ev is not running/restarting: it just returns EAGAIN (the C input module
-- treats a 0-byte read as EPIPE). O_NONBLOCK: never block, neither in open() nor read().
local function openStylusFifo(path)
    local mode = lfs.attributes(path, "mode")
    if mode ~= "named pipe" then
        logger.warn("SamsungE60: no stylus FIFO at", path, "(mode:", mode, "; tsp2ev not running?): buttons only")
        return nil
    end
    local fd = C.open(path, bit.bor(C.O_RDWR, C.O_NONBLOCK, C.O_CLOEXEC))
    if fd < 0 then
        local err = ffi.errno()
        logger.warn("SamsungE60: cannot open", path, ":", ffi.string(C.strerror(err)), "- buttons only")
        return nil
    end
    -- Drop stale events (queued while KOReader was starting/restarting), so that an
    -- old tap is not replayed. tsp2ev writes whole input_events atomically, so the
    -- pipe only ever holds multiples of 16 bytes.
    local buf = ffi.new("uint8_t[4096]")
    local dropped = 0
    for _ = 1, 64 do
        local n = tonumber(C.read(fd, buf, 4096))
        if n <= 0 then break end
        dropped = dropped + n
    end
    if dropped > 0 then
        logger.info("SamsungE60: dropped", dropped / 16, "stale stylus events")
    end
    return fd
end

function SamsungE60:init()
    self.screen = require("ffi/framebuffer_s3cepd"):new{device = self, debug = logger.dbg}
    self.powerd = require("device/generic/powerd"):new{device = self}
    self.input = require("device/input"):new{
        device = self,
        event_map = dofile("frontend/device/samsunge60/event_map.lua"),
    }
    -- Keys only (EV_KEY, no EV_SYN). The C input module EVIOCGRABs it.
    self.input:open("/dev/input/event0")

    -- Stylus (optional). input.fdopen also tries EVIOCGRAB on it: on a FIFO that ioctl
    -- just fails with ENOTTY, and its return value is ignored (harmless).
    local fd = openStylusFifo(TSP_FIFO)
    if fd then
        local ok, err = pcall(self.input.fdopen, self.input, fd, TSP_FIFO, "E60 stylus (tsp2ev)")
        if ok then
            -- Single-touch protocol: contact = ABS_PRESSURE ~= 0, lift = ABS_PRESSURE 0.
            self.input.handleTouchEv = self.input.handleTouchEvLegacy
            logger.info("SamsungE60: stylus enabled via", TSP_FIFO)
        else
            -- input.fdopen closes the fd itself on error
            logger.warn("SamsungE60: input.fdopen failed:", err, "- buttons only")
            fd = nil
        end
    end
    if not fd then
        self.isTouchDevice = no
    end

    Generic.init(self)
end

-- No suspend/standby management: make Power and PM events harmless.
function SamsungE60:setEventHandlers(uimgr)
    uimgr.event_handlers.PowerPress = function()
        logger.info("SamsungE60: Power key pressed (ignored, no suspend support)")
    end
    uimgr.event_handlers.PowerRelease = function() end
    uimgr.event_handlers.Suspend = function() end
    uimgr.event_handlers.Resume = function() end
end

function SamsungE60:suspend() end
function SamsungE60:resume() end
function SamsungE60:powerOff() end
function SamsungE60:reboot() end

return SamsungE60
