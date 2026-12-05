from PIL import Image, ImageDraw, ImageFont
import sys

S = 1024
TITLE = int(sys.argv[1]) if len(sys.argv) > 1 else 232
PILL_TXT = int(sys.argv[2]) if len(sys.argv) > 2 else 140
GAP = int(sys.argv[3]) if len(sys.argv) > 3 else 30
OUT = sys.argv[4] if len(sys.argv) > 4 else "design/icon-1024.png"
SHIFT = float(sys.argv[5]) if len(sys.argv) > 5 else 0.0   # 整体下移，单位为画布高度的比例

def font(p, s):
    try: return ImageFont.truetype(p, s)
    except Exception: return ImageFont.load_default()
EN = "/System/Library/Fonts/SFNS.ttf"
ZH = "/System/Library/Fonts/Hiragino Sans GB.ttc"

def render(frame=False):
    img = Image.new("RGBA", (S,S), (0,0,0,0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0,0,S-1,S-1], radius=int(S*0.225), fill=(255,255,255,255))

    f_t, f_c = font(EN, TITLE), font(ZH, PILL_TXT)
    tb = d.textbbox((0,0), "scrcpy", font=f_t, stroke_width=3)
    th = tb[3]-tb[1]
    lb = d.textbbox((0,0), "投屏中", font=f_c, stroke_width=1)
    lw, lh = lb[2]-lb[0], lb[3]-lb[1]

    pad_x, pad_y = int(PILL_TXT*0.46), int(PILL_TXT*0.26)
    pil_w, pil_h = lw + pad_x*2, lh + pad_y*2
    total = th + GAP + pil_h
    top = int((S - total)//2 + SHIFT*S)
    cx = S/2

    d.text((cx, top - tb[1] + th/2), "scrcpy", font=f_t, fill=(17,17,17,255),
           anchor="mm", stroke_width=3, stroke_fill=(17,17,17,255))
    py = top + th + GAP
    d.rounded_rectangle([cx-pil_w/2, py, cx+pil_w/2, py+pil_h],
                        radius=int(pil_h*0.32), fill=(16,16,16,255))
    d.text((cx, py+pil_h/2), "投屏中", font=f_c, fill=(255,255,255,255),
           anchor="mm", stroke_width=1, stroke_fill=(255,255,255,255))

    if frame:
        d.rounded_rectangle([1,1,S-2,S-2], radius=int(S*0.225), outline=(150,150,155,255), width=2)
    return img, pil_w, pil_h, th

clean, pw, ph, th = render(False)
clean.save(OUT)
for sz in (256,128,64):
    clean.resize((sz,sz), Image.LANCZOS).save(OUT.replace("-1024","-"+str(sz)))

framed, _, _, _ = render(True)
scaled = [(sz, render(True)[0].resize((sz,sz), Image.LANCZOS)) for sz in (256,128,64)]
pad, gap = 44, 64
row_w = sum(s for s,_ in scaled) + gap*(len(scaled)-1)
W = pad*2 + max(1024, row_w)
H = pad*3 + 1024 + max(s for s,_ in scaled)
sheet = Image.new("RGBA", (W,H), (236,237,240,255))
sheet.alpha_composite(framed, ((W-1024)//2, pad))
x = (W - row_w)//2
y = pad*2 + 1024
for s, im in scaled:
    sheet.alpha_composite(im, (x, y + (max(s for s,_ in scaled)-s)//2))
    x += s + gap
sheet.convert("RGB").save("design/icon-preview.png")
print(f"title={TITLE} pill={PILL_TXT} gap={GAP} → 胶囊 {pw}x{ph}，标题高 {th}，内容占宽 {max(pw,0)/S*100:.0f}%")
