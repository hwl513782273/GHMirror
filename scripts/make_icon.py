#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
生成 App 图标（SwitchLink 风格：满铺背景 + 大主体，四角透明，不预烘焙圆角）。
用途：每次构建 App 时自动产出 AppIcon.icns 的素材，并拷入 bundle。
调用时机：build.sh 在编译完成后调用本脚本；也可单独运行 `python3 scripts/make_icon.py build`。
"""

import os
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

# 绘制基准尺寸（2 倍超采样后再降采样，保证边缘平滑）
BASE = 1024
SS = 2
S = BASE * SS

# 主题配色
C_BG_A = (28, 22, 64)      # 左上深靛
C_BG_B = (7, 8, 16)        # 右下近黑
C_SUBJ_A = (255, 255, 255)  # 主体顶部白
C_SUBJ_B = (212, 198, 255)  # 主体底部淡紫


def lerp(a, b, t):
    """线性插值两个 RGB 元组"""
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def build_background():
    """满铺对角渐变 + 左上紫色光晕（加法混合）"""
    # 低分辨率画渐变再放大，速度快且足够平滑
    LOW = 256
    g = Image.new("RGB", (LOW, LOW))
    px = g.load()
    for y in range(LOW):
        for x in range(LOW):
            t = min(1.0, max(0.0, (x / LOW) * 0.55 + (y / LOW) * 0.8))
            px[x, y] = lerp(C_BG_A, C_BG_B, t)
    base = g.resize((S, S), Image.BICUBIC)

    # 紫色光晕：中心亮、四周衰减
    glow = Image.new("RGB", (S, S), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    cx, cy, r = int(S * 0.42), int(S * 0.32), int(S * 0.55)
    gd.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(54, 38, 124))
    glow = glow.filter(ImageFilter.GaussianBlur(S * 0.12))

    return ImageChops.add(base, glow).convert("RGBA")


def build_subject():
    """大主体：下载箭头 + 底部托盘（白→淡紫渐变，带柔和投影）"""
    mask = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(mask)

    W = S / 1024.0  # 按 1024 设计稿坐标换算

    def X(v):
        return int(v * W)

    # 箭头竖杆
    d.rounded_rectangle([X(457), X(140), X(567), X(612)], radius=X(55), fill=255)
    # 箭头三角（尖端向下，与托盘留出呼吸间隙）
    d.polygon([(X(330), X(585)), (X(694), X(585)), (X(512), X(768))], fill=255)
    # 托盘横条（承托感）
    d.rounded_rectangle([X(204), X(818), X(820), X(880)], radius=X(31), fill=255)
    # 托盘两端上翘（做成 U 形开口）
    d.rounded_rectangle([X(204), X(690), X(266), X(880)], radius=X(31), fill=255)
    d.rounded_rectangle([X(758), X(690), X(820), X(880)], radius=X(31), fill=255)

    # 垂直渐变填充
    grad = Image.new("RGB", (1, S))
    gp = grad.load()
    for y in range(S):
        gp[0, y] = lerp(C_SUBJ_A, C_SUBJ_B, y / S)
    grad = grad.resize((S, S))

    subj = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    subj.paste(grad, (0, 0), mask)

    # 柔和投影（向下偏移 + 高斯模糊）
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sm = mask.point(lambda v: int(v * 0.5))
    shadow.paste(Image.new("RGB", (S, S), (5, 3, 18)), (0, 0), sm)
    shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.024))
    shadow = shadow.transform(shadow.size, Image.AFFINE, (1, 0, 0, 0, 1, S * 0.016))

    return shadow, subj


def build_art():
    bg = build_background()
    shadow, subj = build_subject()
    out = Image.alpha_composite(bg, shadow)
    out = Image.alpha_composite(out, subj)

    # 顶部玻璃高光（很弱，仅提质感）
    hl = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hl)
    hd.ellipse([-S * 0.35, -S * 0.78, S * 1.35, S * 0.26], fill=(255, 255, 255, 24))
    hl = hl.filter(ImageFilter.GaussianBlur(S * 0.06))
    out = Image.alpha_composite(out, hl)

    return out.resize((BASE, BASE), Image.LANCZOS)


def mask_one(img, size):
    """按目标尺寸先缩放再套圆角蒙版（保证小档四角 alpha 也为 0）"""
    im = img.resize((size, size), Image.LANCZOS)
    m4 = Image.new("L", (size * 4, size * 4), 0)
    md = ImageDraw.Draw(m4)
    md.rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1],
                         radius=int(size * 4 * 0.225), fill=255)
    m = m4.resize((size, size), Image.LANCZOS)
    im.putalpha(m)
    return im


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "build"
    art = build_art()

    iconset = os.path.join(out_dir, "AppIcon.iconset")
    os.makedirs(iconset, exist_ok=True)

    plan = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_64x64.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]
    for name, size in plan:
        im = mask_one(art, size)
        path = os.path.join(iconset, name)
        im.save(path)
        chk = Image.open(path)
        assert chk.size == (size, size), "尺寸错误 %s: %s" % (name, chk.size)
        # 四角 alpha 必须为 0
        rgba = chk.convert("RGBA")
        for corner in [(0, 0), (size - 1, 0), (0, size - 1), (size - 1, size - 1)]:
            assert rgba.getpixel(corner)[3] == 0, "四角未透明 %s @%s" % (name, corner)

    art.save(os.path.join(out_dir, "AppIcon-1024.png"))

    print("图标已生成：%s（11 档，尺寸与四角 alpha 已逐档核对）" % iconset)
    print("预览图：%s" % os.path.join(out_dir, "AppIcon-1024.png"))


if __name__ == "__main__":
    main()
