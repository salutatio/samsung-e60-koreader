"""Dessin réel pour le faux osascript : Pillow pour les images et le texte, poppler pour les PDF."""
import io, json, math, subprocess, sys
from PIL import Image, ImageDraw, ImageFont, ImageOps
try:
    import pillow_heif; pillow_heif.register_heif_opener()
except ImportError: pass
o = json.loads(sys.argv[1]); out = sys.stdout.buffer
def police(t): return ImageFont.truetype("/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf", round(t), layout_engine=ImageFont.Layout.BASIC)
def ouvrir(q):
    if q["mode"] == "pdf":
        r = subprocess.run(["pdftoppm", "-cropbox", "-png", "-f", str(q["page"]), "-l", str(q["page"]), "-r", str(144 * q["e"]), q["src"]], capture_output=True, check=True)
        return Image.open(io.BytesIO(r.stdout)).convert("RGBA")
    im = Image.open(q["src"]); im.load()
    if q["mode"] == "exif": im = ImageOps.exif_transpose(im)
    im = im.convert("RGBA")
    if q.get("max"): im.thumbnail((q["max"], q["max"]))
    return im
if o["op"] == "largeurs":
    f = police(o["taille"]); print(json.dumps({chr(c): f.getlength(chr(c)) for c in list(range(32, 0x180)) + list(range(0x2010, 0x2040)) + [0x20ac]}))
elif o["op"] == "info": print(json.dumps(ouvrir(o).size))
elif o["op"] == "jpeg": Image.open(o["src"]).convert("L").save(out, "JPEG", quality=90)
elif o["op"] == "pdf":
    import pypdf
    r = pypdf.PdfReader(o["src"], strict=False)
    if r.is_encrypted: print(json.dumps({"verrou": True, "pages": []}))
    else: print(json.dumps({"verrou": False, "pages": [[float(p.cropbox.width), float(p.cropbox.height), p.rotation % 360, float(p.cropbox.left), float(p.cropbox.bottom), [float(p.trimbox.left), float(p.trimbox.bottom), float(p.trimbox.width), float(p.trimbox.height)]] for p in r.pages]}))
else:
    W, H = o["W"], o["H"]; im = Image.new("RGBA", (W, H), (0, 0, 0, 255)); d = ImageDraw.Draw(im)
    for q in o["ops"]:
        if q["t"] == "pave": d.rectangle([round(q["x"]), round(H - q["y"] - q["h"]), round(q["x"] + q["l"]) - 1, round(H - q["y"]) - 1], fill=(q["c"],) * 3 + (255,))
        elif q["t"] == "image":
            s = ouvrir(q)
            if q["mode"] == "pdf":   # position à la fraction de pixel, comme CoreGraphics : moyenne exacte des pixels couverts
                x, y = q["x"], H - q["y"] - q["h"]; X0, Y0, X1, Y1 = max(0, math.floor(x)), max(0, math.floor(y)), min(W, math.ceil(x + q["l"])), min(H, math.ceil(y + q["h"]))
                if X1 <= X0 or Y1 <= Y0: continue
                p = Image.new("RGBA", (s.width + 8, s.height + 8), (255, 255, 255, 255)); p.paste(s, (4, 4))   # poppler rend à 2 pixels par pixel
                s = p.resize((X1 - X0, Y1 - Y0), Image.BOX, box=[max(0, min(m, v)) for v, m in ((4 + 2 * (X0 - x), p.width), (4 + 2 * (Y0 - y), p.height), (4 + 2 * (X1 - x), p.width), (4 + 2 * (Y1 - y), p.height))])
                im.paste(s, (X0, Y0)); continue
            t = (max(1, round(q["l"])), max(1, round(q["h"])))
            if s.size != t: s = s.resize(t, Image.BICUBIC)
            f = Image.new("RGBA", (W, H), (0, 0, 0, 0)); f.paste(s, (round(q["x"]), round(H - q["y"] - q["h"]))); im.alpha_composite(f)
        else:
            f = police(q["taille"]); a, b = f.getmetrics(); d.text((q["x"], H - q["y"] - a - b), q["s"], font=f, fill=(q["c"],) * 3 + (255,))
    im = im.convert("L") if o["n"] == 1 else im
    b = io.BytesIO()
    if o["fmt"] == "tiff": im.save(b, "TIFF")
    else: (im if o["n"] == 1 else im.convert("RGB")).save(b, "BMP")
    out.write(b.getvalue())
