"""生成 scrcpy 投屏窗口用的图标。

版式：白底圆角方块内，两行内容（scrcpy / 黑底「投屏中」）作为整体居中，
再整体下移 5% 抵消"黑带让人眼觉得偏上"的错觉。

关键点：圆角方块不铺满 1024 画布，而是按 macOS 惯例缩到 824pt 居中
（四周各留 100pt 透明边），否则放进 Dock 会比系统图标明显偏大。
"""
from PIL import Image, ImageDraw, ImageFont
import sys
import os

CANVAS = 1024          # 输出画布
MARGIN = 100           # macOS 图标惯例留白
INNER = CANVAS - MARGIN * 2      # 824：圆角方块实际尺寸
SS = 3                 # 超采样倍数，缩回来边缘更干净

TITLE = 272            # 标题字号（按 1024 画布标定）
PILL_TXT = 212         # 胶囊文字字号（用户要求整体 +10%，标题不变）
GAP = 27               # 两行间距
SHIFT = 0.05           # 整体下移比例

def font(p, s):
    try: return ImageFont.truetype(p, s)
    except Exception: return ImageFont.load_default()

def zh_font(s):
    """黑体粗 + 描边再加粗一档（用户反馈仍偏细）"""
    if os.path.exists(ZH):
        return font(ZH, s), max(2, int(s * 0.020))
    return font(ZH_FALLBACK, s), max(2, int(s * 0.020))

EN = "/System/Library/Fonts/SFNS.ttf"
ZH = "/System/Library/Fonts/STHeiti Medium.ttc"      # 黑体-简 粗：比 Hiragino 明显更粗
ZH_FALLBACK = "/System/Library/Fonts/Hiragino Sans GB.ttc"

def draw_inner(frame: bool) -> Image.Image:
    k = INNER / CANVAS * SS          # 把 1024 标定的字号换算到超采样画布
    W = INNER * SS
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, W-1, W-1], radius=int(W*0.225), fill=(255, 255, 255, 255))

    f_t = font(EN, int(TITLE*k))
    f_c, cn_stroke = zh_font(int(PILL_TXT*k))
    tb = d.textbbox((0,0), "scrcpy", font=f_t, stroke_width=int(3*k))
    th = tb[3] - tb[1]
    lb = d.textbbox((0,0), "投屏中", font=f_c, stroke_width=cn_stroke)
    lw, lh = lb[2]-lb[0], lb[3]-lb[1]

    pad_x, pad_y = int(PILL_TXT*k*0.46), int(PILL_TXT*k*0.26)
    pil_w, pil_h = lw + pad_x*2, lh + pad_y*2
    total = th + int(GAP*k) + pil_h
    top = int((W - total)/2 + SHIFT*W)
    cx = W/2

    d.text((cx, top - tb[1] + th/2), "scrcpy", font=f_t, fill=(17,17,17,255),
           anchor="mm", stroke_width=int(3*k), stroke_fill=(17,17,17,255))
    py = top + th + int(GAP*k)
    d.rounded_rectangle([cx-pil_w/2, py, cx+pil_w/2, py+pil_h],
                        radius=int(pil_h*0.32), fill=(16,16,16,255))
    d.text((cx, py+pil_h/2), "投屏中", font=f_c, fill=(255,255,255,255),
           anchor="mm", stroke_width=cn_stroke, stroke_fill=(255,255,255,255))

    if frame:   # 仅预览：1px 外框，用来判断占比
        d.rounded_rectangle([0,0,W-1,W-1], radius=int(W*0.225),
                            outline=(150,150,155,255), width=max(2,int(2*SS)))
    return img.resize((INNER, INNER), Image.LANCZOS)

def compose(frame: bool) -> Image.Image:
    out = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    out.alpha_composite(draw_inner(frame), (MARGIN, MARGIN))
    return out

if __name__ == "__main__":
    clean = compose(False)
    clean.save("design/icon-1024.png")
    for sz in (256, 128, 64, 32):
        clean.resize((sz, sz), Image.LANCZOS).save(f"design/icon-{sz}.png")

    # 预览：带框 1024 + 实际尺寸并排
    framed = compose(True)
    items = [(256, compose(True).resize((256,256), Image.LANCZOS)),
             (128, compose(True).resize((128,128), Image.LANCZOS)),
             (64,  compose(True).resize((64,64),  Image.LANCZOS))]
    pad, gap = 44, 64
    row_w = sum(s for s,_ in items) + gap*(len(items)-1)
    W = pad*2 + max(1024, row_w)
    H = pad*3 + 1024 + max(s for s,_ in items)
    sheet = Image.new("RGBA", (W, H), (236,237,240,255))
    sheet.alpha_composite(framed, ((W-1024)//2, pad))
    x = (W - row_w)//2
    y = pad*2 + 1024
    for s, im in items:
        sheet.alpha_composite(im, (x, y + (max(s for s,_ in items)-s)//2))
        x += s + gap
    sheet.convert("RGB").save("design/icon-preview.png")
    print(f"OK 圆角方块 {INNER}px 居中于 {CANVAS}（四周留白 {MARGIN}），字号 {TITLE}/{PILL_TXT}/间距 {GAP}")
