# SPDX-License-Identifier: GPL-3.0-or-later
"""Direct RegionView3D orbit, pan, zoom, and saved view slots (no fake mouse)."""

from __future__ import annotations

import math
from typing import Any

MIN_VIEW_DISTANCE = 0.05
MAX_VIEW_DISTANCE = 5000.0
ORBIT_RAD_PER_PX = 0.0085
PAN_SCALE_FACTOR = 0.0018
ZOOM_STEP_FACTOR = 0.004


def clamp_zoom_distance(current: float, delta: float) -> float:
    """Exponential zoom clamped safely inside viewport limits (overflow-proof)."""
    exponent = max(-20.0, min(20.0, -delta * ZOOM_STEP_FACTOR))
    next_dist = current * math.exp(exponent)
    return max(MIN_VIEW_DISTANCE, min(MAX_VIEW_DISTANCE, next_dist))


def apply_axis_lock(dx: float, dy: float, axis: str) -> tuple[float, float, float]:
    """Map 2D touch drag to local/world delta vector respecting axis locks."""
    if axis == "X":
        return (dx, 0.0, 0.0)
    if axis == "Y":
        return (0.0, dx, 0.0)
    if axis == "Z":
        return (0.0, 0.0, -dy)
    if axis == "XY":
        return (dx, -dy, 0.0)
    if axis == "XZ":
        return (dx, 0.0, -dy)
    if axis == "YZ":
        return (0.0, dx, -dy)
    return (dx, -dy, 0.0)


def find_3d_view(context: Any) -> tuple[Any, Any, Any] | tuple[None, None, None]:
    """Return `(area, region, region_3d)` for the largest active VIEW_3D viewport."""
    wm = getattr(context, "window_manager", None)
    if wm is None:
        return (None, None, None)
    best = None
    best_area_size = -1
    for win in wm.windows:
        screen = win.screen
        if not screen:
            continue
        for area in screen.areas:
            if area.type != "VIEW_3D":
                continue
            size = area.width * area.height
            if size > best_area_size:
                rv3d = area.spaces.active.region_3d
                reg = next((r for r in area.regions if r.type == "WINDOW"), None)
                if rv3d is not None and reg is not None:
                    best = (area, reg, rv3d)
                    best_area_size = size
    return best if best is not None else (None, None, None)


def tag_redraw_all_3d(context: Any) -> None:
    wm = getattr(context, "window_manager", None)
    if wm is None:
        return
    for win in wm.windows:
        if not win.screen:
            continue
        for area in win.screen.areas:
            if area.type == "VIEW_3D":
                area.tag_redraw()


def apply_orbit(context: Any, da: float, db: float) -> bool:
    from mathutils import Quaternion, Vector

    _area, _reg, rv3d = find_3d_view(context)
    if rv3d is None:
        return False
    if rv3d.view_perspective == "CAMERA":
        rv3d.view_perspective = "PERSP"
    yaw = Quaternion(Vector((0.0, 0.0, 1.0)), -da * ORBIT_RAD_PER_PX)
    rot = yaw @ rv3d.view_rotation
    local_right = rot @ Vector((1.0, 0.0, 0.0))
    pitch = Quaternion(local_right, -db * ORBIT_RAD_PER_PX)
    rv3d.view_rotation = (pitch @ rot).normalized()
    if hasattr(rv3d, "update"):
        rv3d.update()
    return True


def apply_pan(context: Any, da: float, db: float) -> bool:
    from mathutils import Vector

    _area, _reg, rv3d = find_3d_view(context)
    if rv3d is None:
        return False
    scale = max(0.05, float(rv3d.view_distance)) * PAN_SCALE_FACTOR
    right = rv3d.view_rotation @ Vector((1.0, 0.0, 0.0))
    up = rv3d.view_rotation @ Vector((0.0, 1.0, 0.0))
    rv3d.view_location = rv3d.view_location - right * (da * scale) + up * (db * scale)
    if hasattr(rv3d, "update"):
        rv3d.update()
    return True


def apply_zoom(context: Any, delta: float) -> bool:
    _area, _reg, rv3d = find_3d_view(context)
    if rv3d is None:
        return False
    rv3d.view_distance = clamp_zoom_distance(float(rv3d.view_distance), delta)
    if hasattr(rv3d, "update"):
        rv3d.update()
    return True


class SavedViewStore:
    """Stores 4 custom viewport snapshots (`V1`–`V4`) in memory during session."""

    def __init__(self) -> None:
        self.slots: dict[int, dict[str, Any]] = {}

    def mask(self) -> int:
        m = 0
        for idx in self.slots:
            if 0 <= idx < 4:
                m |= 1 << idx
        return m

    def save_slot(self, context: Any, slot: int) -> bool:
        if not (0 <= slot < 4):
            return False
        _area, _reg, rv3d = find_3d_view(context)
        if rv3d is None:
            return False
        self.slots[slot] = {
            "loc": rv3d.view_location.copy(),
            "rot": rv3d.view_rotation.copy(),
            "dist": float(rv3d.view_distance),
            "persp": str(rv3d.view_perspective),
        }
        return True

    def load_slot(self, context: Any, slot: int) -> bool:
        data = self.slots.get(slot)
        if data is None:
            return False
        _area, _reg, rv3d = find_3d_view(context)
        if rv3d is None:
            return False
        rv3d.view_location = data["loc"].copy()
        rv3d.view_rotation = data["rot"].copy()
        rv3d.view_distance = data["dist"]
        rv3d.view_perspective = data["persp"]
        return True


def apply_view_preset(context: Any, preset_id: int) -> bool:
    import bpy

    area, reg, rv3d = find_3d_view(context)
    if rv3d is None or area is None or reg is None:
        return False
    view_map = {
        0: "FRONT",
        1: "BACK",
        2: "RIGHT",
        3: "LEFT",
        4: "TOP",
        5: "BOTTOM",
        6: "CAMERA",
    }
    if preset_id in view_map:
        with context.temp_override(area=area, region=reg):
            bpy.ops.view3d.view_axis(type=view_map[preset_id])
        return True
    if preset_id == 7:
        rv3d.view_perspective = "ORTHO" if rv3d.view_perspective == "PERSP" else "PERSP"
        return True
    if preset_id == 8:
        with context.temp_override(area=area, region=reg):
            bpy.ops.view3d.view_selected()
        return True
    return False
