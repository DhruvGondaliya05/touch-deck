# SPDX-License-Identifier: GPL-3.0-or-later
"""Scene/mode state reader & allowlisted Blender 5.2 LTS operators.

Verified on Blender 5.2.0 LTS: unified paint settings live under
`context.tool_settings.sculpt.unified_paint_settings` (NOT `tool_settings`).
"""

from __future__ import annotations

from typing import Any

from .transform_ops import TransformSession
from .viewport_ops import SavedViewStore, find_3d_view


def _get_sculpt_brush_and_ups(context: Any) -> tuple[Any, Any]:
    sculpt = getattr(context.tool_settings, "sculpt", None)
    if sculpt is None:
        return (None, None)
    ups = getattr(sculpt, "unified_paint_settings", None)
    brush = getattr(sculpt, "brush", None)
    return (brush, ups)


def read_sculpt_values(context: Any) -> tuple[int, float, bool]:
    brush, ups = _get_sculpt_brush_and_ups(context)
    size = 50
    strength = 0.5
    sym_x = False
    sculpt = getattr(context.tool_settings, "sculpt", None)
    if sculpt is not None:
        sym_x = bool(getattr(sculpt, "use_symmetry_x", False))
    if ups is not None and getattr(ups, "use_unified_size", False):
        size = int(getattr(ups, "size", 50))
    elif brush is not None:
        size = int(getattr(brush, "size", 50))
    if ups is not None and getattr(ups, "use_unified_strength", False):
        strength = float(getattr(ups, "strength", 0.5))
    elif brush is not None:
        strength = float(getattr(brush, "strength", 0.5))
    return (size, round(strength, 3), sym_x)


def adjust_brush_size(context: Any, delta_px: int) -> bool:
    brush, ups = _get_sculpt_brush_and_ups(context)
    if ups is not None and getattr(ups, "use_unified_size", False):
        ups.size = max(1, min(500, int(ups.size) + int(delta_px)))
        return True
    if brush is not None:
        brush.size = max(1, min(500, int(brush.size) + int(delta_px)))
        return True
    return False


def adjust_brush_strength(context: Any, delta_x100: int) -> bool:
    brush, ups = _get_sculpt_brush_and_ups(context)
    step = delta_x100 / 100.0
    if ups is not None and getattr(ups, "use_unified_strength", False):
        ups.strength = max(0.0, min(1.0, float(ups.strength) + step))
        return True
    if brush is not None:
        brush.strength = max(0.0, min(1.0, float(brush.strength) + step))
        return True
    return False


def read_state(
    context: Any,
    xform: TransformSession,
    views: SavedViewStore,
) -> dict[str, Any]:
    import bpy

    obj = context.active_object
    mode = str(obj.mode) if obj is not None else "OBJECT"
    ws = context.workspace.name if context.workspace is not None else ""
    scene = context.scene
    screen = context.screen
    brush_size, brush_strength, sym_x = read_sculpt_values(context)

    return {
        "connected": True,
        "version": bpy.app.version_string,
        "mode": mode,
        "workspace": ws,
        "brushSize": brush_size,
        "brushStrength": brush_strength,
        "symmetryX": sym_x,
        "frame": int(scene.frame_current),
        "frameStart": int(scene.frame_start),
        "frameEnd": int(scene.frame_end),
        "playing": bool(screen.is_animation_playing) if screen else False,
        "activeObject": obj.name if obj is not None else "",
        "selectedCount": len(context.selected_objects),
        "transformKind": xform.kind,
        "axisLock": xform.axis,
        "savedViewsMask": views.mask(),
    }


def dispatch_scene_cmd(context: Any, cmd: str, arg_i: int, arg_u: int) -> bool:
    import bpy

    area, reg, _rv3d = find_3d_view(context)

    def run_in_3d(fn: Any) -> bool:
        try:
            if area is not None and reg is not None:
                with context.temp_override(area=area, region=reg):
                    fn()
            else:
                fn()
            return True
        except Exception:
            return False

    if cmd == "set_mode":
        mode_map = {0: "OBJECT", 1: "EDIT", 2: "SCULPT"}
        target = mode_map.get(arg_u)
        if target and context.active_object is not None:
            return run_in_3d(lambda: bpy.ops.object.mode_set(mode=target))
        return False

    if cmd == "brush_size_delta":
        return adjust_brush_size(context, arg_i)

    if cmd == "brush_strength_delta":
        return adjust_brush_strength(context, arg_i)

    if cmd == "brush_symmetry_x":
        sculpt = getattr(context.tool_settings, "sculpt", None)
        if sculpt is not None:
            sculpt.use_symmetry_x = not bool(sculpt.use_symmetry_x)
            return True
        return False

    if cmd == "frame_delta":
        scene = context.scene
        next_f = max(int(scene.frame_start), min(int(scene.frame_end), int(scene.frame_current) + arg_i))
        scene.frame_set(next_f)
        return True

    if cmd == "toggle_play":
        return run_in_3d(lambda: bpy.ops.screen.animation_play())

    if cmd == "jump_start":
        context.scene.frame_set(int(context.scene.frame_start))
        return True

    if cmd == "jump_end":
        context.scene.frame_set(int(context.scene.frame_end))
        return True

    if cmd == "undo":
        return run_in_3d(lambda: bpy.ops.ed.undo())

    if cmd == "redo":
        return run_in_3d(lambda: bpy.ops.ed.redo())

    if cmd == "tool_menu":
        return run_in_3d(lambda: bpy.ops.wm.call_menu(name="VIEW3D_MT_object_context_menu"))

    if cmd == "add_cube":
        return run_in_3d(lambda: bpy.ops.mesh.primitive_cube_add())

    if cmd == "extrude_region":
        return run_in_3d(lambda: bpy.ops.mesh.extrude_region_move())

    if cmd == "subdivide":
        return run_in_3d(lambda: bpy.ops.mesh.subdivide())

    if cmd == "shade_smooth_toggle":
        if context.active_object is not None and context.active_object.type == "MESH":
            return run_in_3d(lambda: bpy.ops.object.shade_smooth())
        return False

    if cmd == "xray_toggle":
        if area is not None:
            shading = area.spaces.active.shading
            shading.show_xray = not bool(shading.show_xray)
            return True
        return False

    return False
