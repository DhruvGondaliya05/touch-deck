#!/usr/bin/env python3
"""Render Touch Deck's approved Phone & PC (Icon E) app icons from SVG.

Uses headless Microsoft Edge (transparent background) so curves match the
vector masters in `design/logo/` to the exact pixel, then resizes with
Lanczos for all Android mipmap densities.
"""

from __future__ import annotations

from pathlib import Path
import subprocess
import tempfile
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
LOGO_DIR = ROOT / "design" / "logo"
MASTER_OUT = ROOT / "design" / "app-icon-1024.png"
ANDROID_RES = ROOT / "mobile" / "android" / "app" / "src" / "main" / "res"

EDGE_CANDIDATES = [
    Path(r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"),
    Path(r"C:\Program Files\Microsoft\Edge\Application\msedge.exe"),
]


def find_edge() -> Path:
    for p in EDGE_CANDIDATES:
        if p.exists():
            return p
    raise RuntimeError("Microsoft Edge not found for SVG rasterization.")


def render_svg(edge: Path, svg_path: Path, out_png: Path, size: int) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        html = Path(tmp) / "render.html"
        svg_markup = svg_path.read_text(encoding="utf-8")
        html.write_text(
            f"""<!doctype html><html><head><meta charset="utf-8"/><style>
html, body {{ margin:0; padding:0; width:{size}px; height:{size}px; background:transparent; overflow:hidden; }}
svg {{ width:{size}px; height:{size}px; display:block; }}
</style></head><body>{svg_markup}</body></html>""",
            encoding="utf-8",
        )
        ud = Path(tmp) / "profile"
        cmd = [
            str(edge),
            "--headless=new",
            "--disable-gpu",
            "--no-first-run",
            "--hide-scrollbars",
            "--default-background-color=00000000",
            f"--user-data-dir={ud}",
            f"--window-size={size},{size}",
            f"--screenshot={out_png}",
            html.as_uri(),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if not out_png.exists():
            raise RuntimeError(f"Edge failed to render {svg_path}: {res.stderr}")


def main() -> None:
    edge = find_edge()
    render_svg(edge, LOGO_DIR / "app-icon-square.svg", MASTER_OUT, 1024)
    print(f"Wrote {MASTER_OUT} ({MASTER_OUT.stat().st_size} bytes)")

    master = Image.open(MASTER_OUT).convert("RGBA")
    with tempfile.TemporaryDirectory() as tmp:
        fg_master_path = Path(tmp) / "fg.png"
        render_svg(edge, LOGO_DIR / "adaptive-foreground.svg", fg_master_path, 432)
        fg_master = Image.open(fg_master_path).convert("RGBA")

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
            fg_master.resize((fg_px, fg_px), Image.Resampling.LANCZOS).save(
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
    print("Updated Android launcher and adaptive icons.")


if __name__ == "__main__":
    main()
