-- test_e60.lua : test D2 autonome (LuaJIT + FFI pur, aucun module KOReader).
--
-- Usage (depuis /home/koreader, MainApp ARRETE !) :
--   ./luajit /home/E60/test_e60.lua [type] [erase_flag] [full|zone]
--     type       : 0 eFULL (defaut), 1 ePART, 2 ePART_SMOOTH, 3 ePART_FASTEST, 4 ePART_CLEAR
--     erase_flag : 1 (defaut, seule valeur verifiee) ou 0
--     full|zone  : full (defaut) = rafraichit tout l'ecran 600x800 ;
--                  zone = rafraichit seulement le rectangle x=0..399 y=0..199
--                  (teste data_x/data_y + rafraichissement partiel d'une zone)
--
-- Ce qui est dessine (convention BB4 native de KOReader : x pair = quartet HAUT) :
--   * fond blanc (0xFF)
--   * diagonale 1 px de (0,0) a (199,199)
--       -> nette et continue : ordre des quartets = celui de KOReader (NIBBLE_SWAP = false)
--       -> en "zigzag"/escalier double : ordre inverse (mettre NIBBLE_SWAP = true
--          dans koreader/ffi/framebuffer_s3cepd.lua, ou KO_E60_NIBBLE_SWAP=1)
--   * bloc noir 100x100 a x=300..399, y=0..99 (aligne sur l'octet : visible dans tous les cas)
--   * 16 barres verticales de gris (niveau 0 = noir a gauche ... 15 = blanc a droite), y=250..549
local ffi = require("ffi")
local bit = require("bit")

ffi.cdef[[
int open(const char *pathname, int flags, ...);
int close(int fd);
int ioctl(int fd, unsigned long request, ...);
void *mmap(void *addr, size_t length, int prot, int flags, int fd, long offset);
int munmap(void *addr, size_t length);
char *strerror(int errnum);
struct s3c_epd_control_data_t {
    uint16_t x, y, data_x, data_y, dfmt, width, height;
    uint8_t erase_flag, buf_index, async_mtd, overlap_check, update_only;
    int type;
};
]]

local function say(...)
    io.write("[test_e60] ", table.concat({...}, " "), "\n")
    io.flush()
end
local function errstr()
    local e = ffi.errno()
    return e .. " (" .. ffi.string(ffi.C.strerror(e)) .. ")"
end

local W, H, LL, SIZE = 600, 800, 300, 240000
local MAP_LEN = 241664 -- SIZE arrondi a 4 Kio
local O_RDWR, PROT_RW, MAP_SHARED = 2, 3, 1
local FBIO_EPD_LD_UPD_ONE_GO = 0x4004405a

local typ = tonumber(arg[1] or "0") or 0
local erase = tonumber(arg[2] or "1") or 1
local mode = arg[3] or "full"
say("type =", typ, "erase_flag =", erase, "mode =", mode)

local sz = ffi.sizeof("struct s3c_epd_control_data_t")
say("sizeof(struct) =", sz, "offset(type) =", ffi.offsetof("struct s3c_epd_control_data_t", "type"))
assert(sz == 24, "taille de structure inattendue")

say("1. open /dev/fb0")
local fd = ffi.C.open("/dev/fb0", O_RDWR)
if fd < 0 then say("ECHEC open :", errstr()); os.exit(1) end

say("2. mmap", MAP_LEN, "octets")
local m = ffi.C.mmap(nil, MAP_LEN, PROT_RW, MAP_SHARED, fd, 0)
if ffi.cast("intptr_t", m) == -1 then say("ECHEC mmap :", errstr()); os.exit(1) end
local p = ffi.cast("uint8_t *", m)

-- x pair -> quartet haut (bits 7..4), x impair -> quartet bas (bits 3..0) ; 0 = noir, 15 = blanc
local function px(x, y, v)
    local o = y * LL + bit.rshift(x, 1)
    if bit.band(x, 1) == 0 then
        p[o] = bit.bor(bit.band(p[o], 0x0F), bit.lshift(v, 4))
    else
        p[o] = bit.bor(bit.band(p[o], 0xF0), v)
    end
end

say("3. fond blanc")
ffi.fill(p, SIZE, 0xFF)

say("4. diagonale 1 px (0,0)-(199,199)")
for i = 0, 199 do px(i, i, 0) end

say("5. bloc noir x=300..399 y=0..99")
for y = 0, 99 do
    ffi.fill(p + y * LL + 150, 50, 0x00)
end

say("6. 16 barres de gris y=250..549 (37 px chacune)")
for g = 0, 15 do
    for y = 250, 549 do
        for x = g * 37, g * 37 + 36 do px(x, y, g) end
    end
end

local d = ffi.new("struct s3c_epd_control_data_t[1]")
if mode == "zone" then
    d[0].x, d[0].y, d[0].width, d[0].height = 0, 0, 400, 200
else
    d[0].x, d[0].y, d[0].width, d[0].height = 0, 0, W, H
end
d[0].data_x, d[0].data_y = d[0].x, d[0].y
d[0].dfmt = 2
d[0].erase_flag = erase
d[0].buf_index, d[0].async_mtd, d[0].overlap_check, d[0].update_only = 0, 0, 0, 0
d[0].type = typ

say("7. ioctl 0x4004405a rect", d[0].x, d[0].y, d[0].width, d[0].height)
local t0 = os.clock()
local ret = ffi.C.ioctl(fd, FBIO_EPD_LD_UPD_ONE_GO, d)
if ret ~= 0 then
    say("ioctl ->", ret, "errno", errstr())
else
    say("ioctl -> 0 (OK), temps CPU", string.format("%.3f s", os.clock() - t0))
end

say("8. munmap / close")
ffi.C.munmap(m, MAP_LEN)
ffi.C.close(fd)
say("fin. Regarder la diagonale : nette = ordre KOReader ; zigzag = ordre inverse.")
