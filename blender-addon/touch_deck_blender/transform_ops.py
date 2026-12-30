# SPDX-License-Identifier: GPL-3.0-or-later
"""Single-undo-step Move / Rotate / Scale gestures with axis locks & precision.

Snapshots exact starting positions/vertices on `begin`, applies relative
deltas on each move, restores exact starting state on `cancel` (Pause or
disconnect), and pushes EXACTLY ONE undo step on `end`.
"""

from __future__ import annotations

import math
from typing import Any

from .viewport_ops import apply_axis_lock

AXIS_NAMES = {
    0: "FREE",
    1: "X",
    2: "Y",
    3: "Z",
    4: "XY",
    5: "XZ",
    6: "YZ",
}

TRANSFORM_KINDS = {
    0: "MOVE",
    1: "ROTATE",
    2: "SCALE",
}


class TransformSession:
    def __init__(self) -> None:
        self.kind: str = ""  # "", "MOVE", "ROTATE", "SCALE"
        self.axis: str = "FREE"
        self.precision: float = 1.0
        self.mode_at_start: str = "OBJECT"
        self.total_a: float = 0.0
        self.total_b: float = 0.0
        self._obj_snapshots: list[tuple[Any, Any, Any, Any, Any]] = []
        self._edit_snapshots: list[tuple[Any, list[tuple[int, Any]]]] = []

    def is_active(self) -> bool:
        return bool(self.kind)

    def set_axis(self, axis_code: int) -> None:
        if axis_code in AXIS_NAMES:
            self.axis = AXIS_NAMES[axis_code]

    def set_precision(self, precision_x100: int) -> None:
        self.precision = max(0.1, min(2.0, precision_x100 / 100.0))

    def begin(self, context: Any, kind_code: int, precision_x100: int = 0) -> bool:
        import bpy
        import bmesh

        kind = TRANSFORM_KINDS.get(kind_code)
        if not kind:
            return False
        if self.is_active():
            self.cancel(context)
        if precision_x100 > 0:
            self.set_precision(precision_x100)

        obj = context.active_object
        mode = obj.mode if obj is not None else "OBJECT"
        self.kind = kind
        self.mode_at_start = mode
        self.total_a = 0.0
        self.total_b = 0.0
        self._obj_snapshots = []
        self._edit_snapshots = []

        if mode == "EDIT" and obj is not None and obj.type == "MESH":
            bm = bmesh.from_edit_mesh(obj.data)
            bm.verts.ensure_lookup_table()
            selected_verts = [(v.index, v.co.copy()) for v in bm.verts if v.select]
            if not selected_verts:
                self.kind = ""
                return False
            self._edit_snapshots.append((obj, selected_verts))
            return True

        selected = list(context.selected_objects)
        if not selected and obj is not None:
            selected = [obj]
        if not selected:
            self.kind = ""
            return False
        for o in selected:
            self._obj_snapshots.append(
                (
                    o,
                    o.location.copy(),
                    o.rotation_euler.copy(),
                    o.rotation_quaternion.copy(),
                    o.scale.copy(),
                )
            )
        return True

    def apply_delta(self, context: Any, da: float, db: float) -> bool:
        import bmesh
        from mathutils import Euler, Quaternion, Vector

        if not self.is_active():
            return False
        self.total_a += da * self.precision
        self.total_b += db * self.precision

        if self.mode_at_start == "EDIT" and self._edit_snapshots:
            for obj, verts in self._edit_snapshots:
                if obj.data is None or obj.mode != "EDIT":
                    continue
                bm = bmesh.from_edit_mesh(obj.data)
                bm.verts.ensure_lookup_table()
                centroid = Vector((0.0, 0.0, 0.0))
                for _idx, orig in verts:
                    centroid += orig
                centroid /= float(len(verts))

                if self.kind == "MOVE":
                    dx, dy, dz = apply_axis_lock(self.total_a * 0.01, self.total_b * 0.01, self.axis)
                    offset = Vector((dx, dy, dz))
                    for idx, orig in verts:
                        bm.verts[idx].co = orig + offset
                elif self.kind == "ROTATE":
                    angle = self.total_a * 0.012
                    axis_vec = Vector(
                        (1.0, 0.0, 0.0)
                        if self.axis == "X"
                        else (0.0, 1.0, 0.0)
                        if self.axis == "Y"
                        else (0.0, 0.0, 1.0)
                    )
                    rot = Quaternion(axis_vec, angle).to_matrix()
                    for idx, orig in verts:
                        bm.verts[idx].co = centroid + rot @ (orig - centroid)
                elif self.kind == "SCALE":
                    factor = max(0.05, 1.0 + self.total_a * 0.008)
                    sx = factor if self.axis in ("FREE", "X", "XY", "XZ") else 1.0
                    sy = factor if self.axis in ("FREE", "Y", "XY", "YZ") else 1.0
                    sz = factor if self.axis in ("FREE", "Z", "XZ", "YZ") else 1.0
                    for idx, orig in verts:
                        rel = orig - centroid
                        bm.verts[idx].co = centroid + Vector((rel.x * sx, rel.y * sy, rel.z * sz))
                bmesh.update_edit_mesh(obj.data)
            return True

        for obj, loc0, eul0, quat0, scale0 in self._obj_snapshots:
            if self.kind == "MOVE":
                dx, dy, dz = apply_axis_lock(self.total_a * 0.01, self.total_b * 0.01, self.axis)
                obj.location = loc0 + Vector((dx, dy, dz))
            elif self.kind == "ROTATE":
                angle = self.total_a * 0.012
                if self.axis == "X":
                    delta_e = Euler((angle, 0.0, 0.0))
                elif self.axis == "Y":
                    delta_e = Euler((0.0, angle, 0.0))
                else:
                    delta_e = Euler((0.0, 0.0, angle))
                if obj.rotation_mode == "QUATERNION":
                    obj.rotation_quaternion = (delta_e.to_quaternion() @ quat0).normalized()
                else:
                    obj.rotation_euler = Euler((eul0.x + delta_e.x, eul0.y + delta_e.y, eul0.z + delta_e.z))
            elif self.kind == "SCALE":
                factor = max(0.05, 1.0 + self.total_a * 0.008)
                sx = factor if self.axis in ("FREE", "X", "XY", "XZ") else 1.0
                sy = factor if self.axis in ("FREE", "Y", "XY", "YZ") else 1.0
                sz = factor if self.axis in ("FREE", "Z", "XZ", "YZ") else 1.0
                obj.scale = Vector((scale0.x * sx, scale0.y * sy, scale0.z * sz))
        return True

    def end(self, context: Any) -> bool:
        import bpy

        if not self.is_active():
            return False
        label = f"Touch Deck {self.kind.title()}"
        self.kind = ""
        self._obj_snapshots = []
        self._edit_snapshots = []
        self.total_a = 0.0
        self.total_b = 0.0
        try:
            bpy.ops.ed.undo_push(message=label)
        except Exception:
            pass
        return True

    def cancel(self, context: Any) -> bool:
        import bmesh

        if not self.is_active():
            return False
        try:
            for obj, verts in self._edit_snapshots:
                try:
                    if obj.data is not None and obj.mode == "EDIT":
                        bm = bmesh.from_edit_mesh(obj.data)
                        bm.verts.ensure_lookup_table()
                        for idx, orig in verts:
                            if idx < len(bm.verts):
                                bm.verts[idx].co = orig.copy()
                        bmesh.update_edit_mesh(obj.data)
                except Exception:
                    continue
            for obj, loc0, eul0, quat0, scale0 in self._obj_snapshots:
                try:
                    obj.location = loc0.copy()
                    obj.rotation_euler = eul0.copy()
                    obj.rotation_quaternion = quat0.copy()
                    obj.scale = scale0.copy()
                except Exception:
                    continue
        finally:
            self.kind = ""
            self._obj_snapshots = []
            self._edit_snapshots = []
            self.total_a = 0.0
            self.total_b = 0.0
        return True
