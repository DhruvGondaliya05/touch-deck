# SPDX-License-Identifier: GPL-3.0-or-later
"""Touch Deck Bridge — Blender 5.2 LTS Extension (GPL-3.0-or-later).

All `bpy` calls execute strictly on Blender's main thread via `bpy.app.timers`.
"""

from __future__ import annotations

import queue
import time
from typing import Any

import bpy
from bpy.props import IntProperty, StringProperty
from bpy.types import AddonPreferences, Operator, Panel

from .bridge_client import LocalBridgeClient
from .scene_state import dispatch_scene_cmd, read_state
from .transform_ops import TransformSession
from .viewport_ops import (
    SavedViewStore,
    apply_orbit,
    apply_pan,
    apply_view_preset,
    apply_zoom,
    tag_redraw_all_3d,
)

_client: LocalBridgeClient | None = None
_xform = TransformSession()
_views = SavedViewStore()
_last_state_push = 0.0
_last_mode_key = ""


def execute_command(context: Any, msg: dict[str, Any]) -> bool:
    """Apply one allowlisted bridge command on Blender's main thread."""
    cmd = str(msg.get("cmd", ""))
    a = float(msg.get("a", 0.0))
    b = float(msg.get("b", 0.0))
    arg_i = int(msg.get("i", 0))
    arg_u = int(msg.get("u", 0))

    if cmd == "orbit":
        return apply_orbit(context, a, b)
    if cmd == "pan":
        return apply_pan(context, a, b)
    if cmd == "zoom":
        return apply_zoom(context, a if a != 0.0 else b)
    if cmd == "transform_begin":
        return _xform.begin(context, arg_u, arg_i)
    if cmd == "transform_delta":
        return _xform.apply_delta(context, a, b)
    if cmd == "transform_end":
        return _xform.end(context)
    if cmd == "transform_cancel":
        return _xform.cancel(context)
    if cmd == "set_axis":
        _xform.set_axis(arg_u)
        return True
    if cmd == "set_precision":
        _xform.set_precision(arg_i)
        return True
    if cmd == "view_preset":
        return apply_view_preset(context, arg_u)
    if cmd == "save_view_slot":
        return _views.save_slot(context, arg_u)
    if cmd == "load_view_slot":
        return _views.load_slot(context, arg_u)
    return dispatch_scene_cmd(context, cmd, arg_i, arg_u)


def _timer_pump() -> float:
    global _last_state_push, _last_mode_key
    client = _client
    if client is None:
        return 0.5

    dirty = False
    while True:
        try:
            msg = client.inbox.get_nowait()
        except queue.Empty:
            break
        try:
            if execute_command(bpy.context, msg):
                dirty = True
        except Exception:
            pass

    if dirty:
        tag_redraw_all_3d(bpy.context)

    if client.connected:
        now = time.monotonic()
        obj = bpy.context.active_object
        mode_key = (
            f"{obj.mode if obj else 'OBJECT'}|"
            f"{bpy.context.workspace.name if bpy.context.workspace else ''}|"
            f"{bpy.context.scene.frame_current}|"
            f"{_xform.kind}|{_xform.axis}|{_views.mask()}"
        )
        if dirty or mode_key != _last_mode_key or (now - _last_state_push) >= 0.12:
            _last_state_push = now
            _last_mode_key = mode_key
            try:
                client.send_state(read_state(bpy.context, _xform, _views))
            except Exception:
                pass
        return 0.016
    return 0.25


def _start_bridge(context: Any) -> None:
    global _client
    _stop_bridge()
    prefs = context.preferences.addons.get(__package__)
    cfg_path = prefs.preferences.config_path if prefs else ""
    port_ovr = prefs.preferences.port_override if prefs else 0
    tok_ovr = prefs.preferences.token_override if prefs else ""
    _client = LocalBridgeClient(
        config_path=cfg_path,
        port_override=port_ovr,
        token_override=tok_ovr,
    )
    _client.start()
    if not bpy.app.timers.is_registered(_timer_pump):
        bpy.app.timers.register(_timer_pump, first_interval=0.05, persistent=True)


def _stop_bridge() -> None:
    global _client
    if _xform.is_active():
        try:
            _xform.cancel(bpy.context)
        except Exception:
            pass
    if bpy.app.timers.is_registered(_timer_pump):
        bpy.app.timers.unregister(_timer_pump)
    if _client is not None:
        _client.stop()
        _client = None


class TouchDeckPreferences(AddonPreferences):
    bl_idname = __package__

    config_path: StringProperty(
        name="Bridge Config Path",
        description="Leave blank to auto-detect Touch Deck's blender-bridge.json",
        subtype="FILE_PATH",
        default="",
    )
    port_override: IntProperty(
        name="Port Override",
        description="Optional localhost port (0 = use config file)",
        default=0,
        min=0,
        max=65535,
    )
    token_override: StringProperty(
        name="Token Override",
        description="Optional 64-char hex secret token",
        subtype="PASSWORD",
        default="",
    )

    def draw(self, _context: Any) -> None:
        layout = self.layout
        layout.label(text="Connects strictly to 127.0.0.1 with a secret token.")
        layout.prop(self, "config_path")
        layout.prop(self, "port_override")
        layout.prop(self, "token_override")


class TOUCHDECK_OT_connect(Operator):
    bl_idname = "touchdeck.connect"
    bl_label = "Connect to Touch Deck"
    bl_description = "Connect Blender to the local Touch Deck PC app"

    def execute(self, context: Any) -> set[str]:
        _start_bridge(context)
        self.report({"INFO"}, "Connecting to Touch Deck on 127.0.0.1...")
        return {"FINISHED"}


class TOUCHDECK_OT_disconnect(Operator):
    bl_idname = "touchdeck.disconnect"
    bl_label = "Disconnect"
    bl_description = "Disconnect Blender from Touch Deck"

    def execute(self, _context: Any) -> set[str]:
        _stop_bridge()
        return {"FINISHED"}


class TOUCHDECK_OT_save_view(Operator):
    bl_idname = "touchdeck.save_view"
    bl_label = "Save View"
    slot: IntProperty(default=0, min=0, max=3)

    def execute(self, context: Any) -> set[str]:
        _views.save_slot(context, self.slot)
        return {"FINISHED"}


class TOUCHDECK_PT_panel(Panel):
    bl_label = "Touch Deck"
    bl_idname = "TOUCHDECK_PT_panel"
    bl_space_type = "VIEW_3D"
    bl_region_type = "UI"
    bl_category = "Touch Deck"

    def draw(self, _context: Any) -> None:
        layout = self.layout
        if _client is not None and _client.connected:
            layout.label(text=f"Connected (127.0.0.1:{_client.port})", icon="CHECKMARK")
            layout.operator("touchdeck.disconnect", icon="UNLINKED")
        else:
            layout.label(text="Disconnected", icon="ERROR")
            if _client is not None and _client.last_error:
                layout.label(text=_client.last_error)
            layout.operator("touchdeck.connect", icon="LINKED")

        box = layout.box()
        box.label(text="Saved Views (Phone V1–V4)")
        row = box.row(align=True)
        for idx in range(4):
            op = row.operator("touchdeck.save_view", text=f"V{idx + 1}")
            op.slot = idx


_CLASSES = (
    TouchDeckPreferences,
    TOUCHDECK_OT_connect,
    TOUCHDECK_OT_disconnect,
    TOUCHDECK_OT_save_view,
    TOUCHDECK_PT_panel,
)


def register() -> None:
    for cls in _CLASSES:
        bpy.utils.register_class(cls)
    _start_bridge(bpy.context)


def unregister() -> None:
    _stop_bridge()
    for cls in reversed(_CLASSES):
        bpy.utils.unregister_class(cls)
