#!/usr/bin/env python3
"""Generate Touch Deck v1.0 app icons for Windows (Tauri) and Android (Flutter).

Matches the Field Studio instrument mark from `desktop/src/BrandMark.tsx`:
matte anodized dark slate (#14181f / #1a2029), crisp outer encoder ring
(#eef3fa), subtle dial ticks, and solid matte Cobalt center dot (#5b9dff).
"""

from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
MASTER_OUT = ROOT / "design" / "app-icon-1024.png"
ANDROID_RES = ROOT / "mobile" / "android" / "app" / "src" / "main" / "res"

BG = (20, 24, 31, 255)          # #14181f
SURFACE = (28, 35, 45, 255)     # subtle anodized top
WELL = (13, 16, 21, 255)        # #0d1015
RIM_LIGHT = (72, 86, 112, 255)
TICK = (97, 114, 143, 115)      # borderControl at ~45% alpha
TEXT = (238, 243, 250, 255)     # #eef3fa
SIGNAL = (91, 157, 255, 255)    # #5b9dff


def draw_mark_on(
    canvas: Image.Image,
    cx: float,
    cy: float,
    outer_r: float,
    include_well: bool = True,
) -> None:
    draw = ImageDraw.Draw(canvas, "RGBA")

    if include_well:
        well_r = outer_r * 1.28
        draw.ellipse(
            [cx - well_r, cy - well_r, cx + well_r, cy + well_r],
            fill=WELL,
            outline=(44, 53, 69, 255),
            width=max(2, int(round(outer_r * 0.032))),
        )
        # Subtle 12-position rotary encoder ticks around outer bevel
        tick_r0 = outer_r * 1.12
        tick_r1 = outer_r * 1.21
        tick_w = max(2, int(round(outer_r * 0.032)))
        for i in range(12):
            ang = math.radians(i * 30 - 90)
            x0 = cx + math.cos(ang) * tick_r0
            y0 = cy + math.sin(ang) * tick_r0
            x1 = cx + math.cos(ang) * tick_r1
            y1 = cy + math.sin(ang) * tick_r1
            color = (91, 157, 255, 200) if i == 0 else TICK
            draw.line([(x0, y0), (x1, y1)], fill=color, width=tick_w)

    # Crisp thin precision ring matching BrandMark.tsx (r=7.4, stroke=1.6)
    stroke = max(4, int(round(outer_r * (1.25 / 7.4))))
    draw.ellipse(
        [cx - outer_r, cy - outer_r, cx + outer_r, cy + outer_r],
        outline=TEXT,
        width=stroke,
    )

    # Clean matte Cobalt signal dot (no eyeball halo or specular spot)
    dot_r = outer_r * 0.36
    draw.ellipse(
        [cx - dot_r, cy - dot_r, cx + dot_r, cy + dot_r],
        fill=SIGNAL,
    )


def render_master(size: int = 1024) -> Image.Image:
    scale = 4
    s = size * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, "RGBA")

    pad = int(s * 0.05)
    radius = int(s * 0.22)
    draw.rounded_rectangle([pad, pad, s - pad, s - pad], radius=radius, fill=BG)

    # Subtle matte top-lit anodized surface sheen
    bevel = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    bdraw = ImageDraw.Draw(bevel, "RGBA")
    top_h = int(s * 0.58)
    bdraw.rounded_rectangle([pad, pad, s - pad, s - pad], radius=radius, fill=SURFACE)
    mask = Image.new("L", (s, s), 0)
    mdraw = ImageDraw.Draw(mask)
    for y in range(pad, top_h):
        alpha = int(150 * (1.0 - (y - pad) / max(1, top_h - pad)))
        mdraw.line([(0, y), (s, y)], fill=alpha)
    img = Image.composite(bevel, img, mask)

    draw = ImageDraw.Draw(img, "RGBA")
    draw.rounded_rectangle(
        [pad, pad, s - pad, s - pad],
        radius=radius,
        outline=RIM_LIGHT,
        width=max(2, int(s * 0.01)),
    )

    draw_mark_on(img, s / 2.0, s / 2.0, s * 0.26, include_well=True)
    return img.resize((size, size), Image.Resampling.LANCZOS)


def render_adaptive_foreground(size: int = 432) -> Image.Image:
    """Android adaptive icon foreground (keep mark inside 66% safe zone)."""
    scale = 4
    s = size * scale
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    draw_mark_on(img, s / 2.0, s / 2.0, s * 0.20, include_well=True)
    return img.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    master = render_master(1024)
    MASTER_OUT.parent.mkdir(parents=True, exist_ok=True)
    master.save(MASTER_OUT, "PNG")
    print(f"Wrote {MASTER_OUT} ({master.size[0]}x{master.size[1]})")

    densities = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    fg_densities = {
        "mipmap-mdpi": 108,
        "mipmap-hdpi": 162,
        "mipmap-xhdpi": 216,
        "mipmap-xxhdpi": 324,
        "mipmap-xxxhdpi": 432,
    }
    for folder, px in densities.items():
        out_dir = ANDROID_RES / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        master.resize((px, px), Image.Resampling.LANCZOS).save(
            out_dir / "ic_launcher.png", "PNG"
        )
        fg_px = fg_densities[folder]
        render_adaptive_foreground(fg_px).save(
            out_dir / "ic_launcher_foreground.png", "PNG"
        )

    anydpi = ANDROID_RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
""",
        encoding="utf-8",
    )
    values_dir = ANDROID_RES / "values"
    values_dir.mkdir(parents=True, exist_ok=True)
    (values_dir / "colors.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#14181F</color>
</resources>
""",
        encoding="utf-8",
    )
    print("Updated Android mipmap and adaptive icon resources.")


if __name__ == "__main__":
    main()
