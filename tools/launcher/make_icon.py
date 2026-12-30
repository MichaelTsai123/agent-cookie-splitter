"""Draw icon.png / icon.ico: a chocolate-chip cookie split in two halves."""
from PIL import Image, ImageDraw

S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

cx, cy, r = S // 2, S // 2, 400
gap = 46          # half-width of the cut
tilt = 70         # vertical offset between halves (split look)
cookie = (222, 164, 92, 255)
edge = (146, 94, 44, 255)
chip = (92, 54, 28, 255)

def half(side, dy):
    # side=-1 left, +1 right; draw a semicircle-ish half with flat cut edge
    x0 = cx - r + side * gap if side > 0 else cx - r - gap
    # full circle shifted, then mask to one side of the cut
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    ox = side * gap
    ld.ellipse([cx - r + ox, cy - r + dy, cx + r + ox, cy + r + dy],
               fill=cookie, outline=edge, width=26)
    mask = Image.new("L", (S, S), 0)
    md = ImageDraw.Draw(mask)
    if side < 0:
        md.rectangle([0, 0, cx - gap, S], fill=255)
    else:
        md.rectangle([cx + gap, 0, S, S], fill=255)
    layer.putalpha(Image.composite(layer.getchannel("A"),
                                     Image.new("L", (S, S), 0), mask))
    return layer

img.alpha_composite(half(-1, -tilt // 2))
img.alpha_composite(half(1, tilt // 2))
d = ImageDraw.Draw(img)

chips = [(-210, -190, 52), (-120, -40, 42), (-250, 90, 46), (-90, 210, 50),
         (-300, -30, 36), (170, -230, 46), (250, -60, 54), (130, 60, 40),
         (230, 180, 48), (90, 250, 38)]
for i, (dx, dy, cr) in enumerate(chips):
    off = -tilt // 2 if dx < 0 else tilt // 2
    x, y = cx + dx, cy + dy + off
    d.ellipse([x - cr, y - cr, x + cr, y + cr], fill=chip)

img = img.resize((512, 512), Image.LANCZOS)
img.save("icon.png")
img.save("icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48),
                             (64, 64), (128, 128), (256, 256)])
print("icon.png + icon.ico written")
