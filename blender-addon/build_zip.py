#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Package the Touch Deck Blender 5.2+ extension into a flat-root .zip file.

Used by GitHub Actions CI, local builds, and anyone building from source so
`desktop/src-tauri/tauri.conf.json` always finds the bundled extension zip.
"""

from __future__ import annotations

from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parent
SRC_DIR = ROOT / "touch_deck_blender"
DIST_DIR = ROOT / "dist"


def read_manifest_version() -> str:
    manifest = (SRC_DIR / "blender_manifest.toml").read_text(encoding="utf-8")
    match = re.search(r'^version\s*=\s*"([^"]+)"', manifest, flags=re.MULTILINE)
    if not match:
        raise RuntimeError("Could not find version in blender_manifest.toml")
    return match.group(1)


def main() -> None:
    version = read_manifest_version()
    out_path = DIST_DIR / f"touch_deck_blender-{version}.zip"
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for path in sorted(SRC_DIR.rglob("*")):
            if path.is_file() and "__pycache__" not in path.parts and path.suffix != ".pyc":
                zf.write(path, path.relative_to(SRC_DIR).as_posix())
    print(f"Wrote {out_path} ({out_path.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
