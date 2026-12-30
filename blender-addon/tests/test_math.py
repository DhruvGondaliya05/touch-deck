# SPDX-License-Identifier: GPL-3.0-or-later
"""Pure math and protocol tests runnable with Blender's bundled Python."""

from __future__ import annotations

import os
from pathlib import Path
import sys
import types
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from touch_deck_blender.bridge_client import parse_command_line  # noqa: E402
from touch_deck_blender.transform_ops import TransformSession  # noqa: E402
from touch_deck_blender.viewport_ops import (  # noqa: E402
    MAX_VIEW_DISTANCE,
    MIN_VIEW_DISTANCE,
    apply_axis_lock,
    clamp_zoom_distance,
)


class _BrokenObject:
    @property
    def location(self):
        raise RuntimeError("deleted object")

    @location.setter
    def location(self, _v):
        raise RuntimeError("deleted object")


class _Vec:
    def copy(self):
        return self


class ViewportMathTests(unittest.TestCase):
    def test_axis_locks(self) -> None:
        self.assertEqual(apply_axis_lock(10.0, 5.0, "X"), (10.0, 0.0, 0.0))
        self.assertEqual(apply_axis_lock(10.0, 5.0, "Y"), (0.0, 10.0, 0.0))
        self.assertEqual(apply_axis_lock(10.0, 5.0, "Z"), (0.0, 0.0, -5.0))
        self.assertEqual(apply_axis_lock(10.0, 5.0, "FREE"), (10.0, -5.0, 0.0))

    def test_zoom_clamping(self) -> None:
        self.assertEqual(clamp_zoom_distance(1.0, 999999.0), MIN_VIEW_DISTANCE)
        self.assertEqual(clamp_zoom_distance(1.0, -999999.0), MAX_VIEW_DISTANCE)
        self.assertLess(clamp_zoom_distance(10.0, 50.0), 10.0)
        self.assertGreater(clamp_zoom_distance(10.0, -50.0), 10.0)

    def test_command_line_parser_bounds(self) -> None:
        self.assertIsNone(parse_command_line(""))
        self.assertIsNone(parse_command_line("not json"))
        self.assertIsNone(parse_command_line("[" + "1," * 3000 + "1]"))
        ok = parse_command_line('{"type":"cmd","cmd":"orbit","a":12,"b":-4}')
        self.assertEqual(ok["cmd"], "orbit")
        self.assertEqual(ok["a"], 12)

    def test_transform_cancel_clears_state_even_if_object_deleted(self) -> None:
        fake_bmesh = types.SimpleNamespace(
            from_edit_mesh=lambda _d: None,
            update_edit_mesh=lambda _d: None,
        )
        prev = sys.modules.get("bmesh")
        sys.modules["bmesh"] = fake_bmesh
        try:
            sess = TransformSession()
            sess.kind = "MOVE"
            sess._obj_snapshots = [(_BrokenObject(), _Vec(), _Vec(), _Vec(), _Vec())]
            self.assertTrue(sess.cancel(None))
            self.assertFalse(sess.is_active())
            self.assertEqual(sess._obj_snapshots, [])
        finally:
            if prev is None:
                sys.modules.pop("bmesh", None)
            else:
                sys.modules["bmesh"] = prev


if __name__ == "__main__":
    os.environ.setdefault("PYTHONDONTWRITEBYTECODE", "1")
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(ViewportMathTests)
    res = unittest.TextTestRunner(verbosity=2).run(suite)
    sys.exit(0 if res.wasSuccessful() else 1)
