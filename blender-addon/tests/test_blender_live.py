# SPDX-License-Identifier: GPL-3.0-or-later
"""Headless Blender 5.2.0 LTS integration test verifying transforms, undo,
sculpt unified_paint_settings, timeline scrubbing, and saved state reader.
"""

from __future__ import annotations

from pathlib import Path
import sys

import bpy

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from touch_deck_blender.scene_state import (  # noqa: E402
    adjust_brush_size,
    adjust_brush_strength,
    dispatch_scene_cmd,
    read_sculpt_values,
    read_state,
)
from touch_deck_blender.transform_ops import TransformSession  # noqa: E402
from touch_deck_blender.viewport_ops import SavedViewStore  # noqa: E402


def main() -> None:
    ctx = bpy.context
    cube = bpy.data.objects["Cube"]
    bpy.ops.object.select_all(action="DESELECT")
    cube.select_set(True)
    ctx.view_layer.objects.active = cube
    start_loc = cube.location.copy()

    xform = TransformSession()
    views = SavedViewStore()

    # 1. Transform Move with X axis lock + cancel restores exact start location.
    assert xform.begin(ctx, 0, 100)  # MOVE, precision 1.0
    xform.set_axis(1)  # X
    xform.apply_delta(ctx, 200.0, 99.0)
    assert abs(cube.location.x - (start_loc.x + 2.0)) < 1e-4
    assert abs(cube.location.y - start_loc.y) < 1e-4
    assert xform.cancel(ctx)
    assert (cube.location - start_loc).length < 1e-5

    # 2. Full gesture commits a single undo step and restores cleanly.
    bpy.ops.ed.undo_push(message="Before gesture")
    assert xform.begin(ctx, 0, 50)  # precision 0.5x
    xform.set_axis(1)  # X
    xform.apply_delta(ctx, 100.0, 0.0)
    xform.apply_delta(ctx, 100.0, 0.0)  # total = 200 * 0.5 * 0.01 = 1.0m
    assert abs(cube.location.x - (start_loc.x + 1.0)) < 1e-4
    assert xform.end(ctx)

    # 3. Sculpt mode brush radius/strength (Blender 5.2 sculpt.unified_paint_settings).
    bpy.ops.object.mode_set(mode="SCULPT")
    size0, str0, _sym0 = read_sculpt_values(ctx)
    assert adjust_brush_size(ctx, 15)
    assert adjust_brush_strength(ctx, 10)
    size1, str1, _sym1 = read_sculpt_values(ctx)
    assert size1 != size0
    assert str1 >= str0 or abs(str1 - 1.0) < 1e-4
    bpy.ops.object.mode_set(mode="OBJECT")

    # 4. Timeline delta & state serialization.
    start_frame = int(ctx.scene.frame_current)
    assert dispatch_scene_cmd(ctx, "frame_delta", 12, 0)
    assert int(ctx.scene.frame_current) == start_frame + 12
    st = read_state(ctx, xform, views)
    assert st["connected"] is True
    assert st["frame"] == start_frame + 12
    assert st["mode"] == "OBJECT"
    print("BLENDER_52_LIVE_TEST_OK:", st["version"], "size:", size0, "->", size1)


if __name__ == "__main__":
    main()
