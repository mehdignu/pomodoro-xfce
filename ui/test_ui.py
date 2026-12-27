"""Unit and security tests for the pure helper functions in ui/pomodoro-xfce-ui."""

from __future__ import annotations

import importlib.machinery
import importlib.util
import os
import stat
import tempfile
import unittest
from pathlib import Path

UI_SCRIPT = Path(__file__).resolve().parent / "pomodoro-xfce-ui"


def load_ui_module():
    loader = importlib.machinery.SourceFileLoader("pomodoro_xfce_ui", str(UI_SCRIPT))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


ui = load_ui_module()


class TestUiHelpers(unittest.TestCase):
    def test_hex_color_validation_blocks_css_injection(self) -> None:
        self.assertTrue(ui.is_safe_hex_color("#FF6B6B"))
        self.assertTrue(ui.is_safe_hex_color("#abc"))
        self.assertTrue(ui.is_safe_hex_color("#112233FF"))
        self.assertFalse(ui.is_safe_hex_color("#FF0000; background: url(http://evil)"))
        self.assertFalse(ui.is_safe_hex_color("red"))
        self.assertFalse(ui.is_safe_hex_color("#GGGGGG"))
        self.assertFalse(ui.is_safe_hex_color(None))

    def test_pick_accent_color_falls_back_on_malicious_config(self) -> None:
        snap = {
            "status": "Running",
            "phase": "Work",
            "config": {"color_work": "#FF0000 } * { color: red"},
        }
        self.assertEqual(ui.pick_accent_color(snap), "#FF6B6B")

        snap_break = {
            "status": "Running",
            "phase": "ShortBreak",
            "config": {"color_short_break": "#00AA99"},
        }
        self.assertEqual(ui.pick_accent_color(snap_break), "#00AA99")

    def test_progress_fraction_clamped(self) -> None:
        self.assertAlmostEqual(ui.compute_progress_fraction(1500, 1500), 0.0)
        self.assertAlmostEqual(ui.compute_progress_fraction(750, 1500), 0.5)
        self.assertAlmostEqual(ui.compute_progress_fraction(0, 1500), 1.0)
        self.assertAlmostEqual(ui.compute_progress_fraction(9999, 1500), 0.0)
        self.assertAlmostEqual(ui.compute_progress_fraction(10, 0), 0.0)
        self.assertAlmostEqual(ui.compute_progress_fraction("bad", 100), 0.0)

    def test_parse_status_json_rejects_oversized_or_non_object(self) -> None:
        ok = ui.parse_status_json('{"phase":"Work","remaining_secs":1500}')
        self.assertEqual(ok["phase"], "Work")

        with self.assertRaises(ValueError):
            ui.parse_status_json("[" + "1," * 10 + "1]")

        with self.assertRaises(ValueError):
            ui.parse_status_json(" " * (ui.MAX_JSON_BYTES + 10) + "{}")

    def test_diff_config_updates_only_changed_fields(self) -> None:
        current = {
            "work_minutes": 25,
            "short_break_minutes": 5,
            "sound_enabled": True,
            "click_action": "toggle",
        }
        desired = {
            "work_minutes": 50,
            "short_break_minutes": 5,
            "sound_enabled": False,
            "click_action": "gui",
        }
        self.assertEqual(
            ui.diff_config_updates(current, desired),
            [("work", "50"), ("sound", "false"), ("click-action", "gui")],
        )

    def test_is_safe_executable_rejects_world_writable_and_relative(self) -> None:
        self.assertFalse(ui.is_safe_executable("pomodoro-xfce"))
        with tempfile.TemporaryDirectory() as tmp:
            good = os.path.join(tmp, "pomodoro-xfce")
            with open(good, "w", encoding="utf-8") as f:
                f.write("#!/bin/sh\n")
            os.chmod(good, 0o755)
            self.assertTrue(ui.is_safe_executable(good))

            # World-writable executable must be rejected.
            os.chmod(good, 0o777)
            self.assertFalse(ui.is_safe_executable(good))

            # Non-executable regular file must be rejected.
            os.chmod(good, 0o600)
            self.assertFalse(ui.is_safe_executable(good))

            # Restore 0755 and verify sibling resolution picks it up.
            os.chmod(good, 0o755)
            fake_ui = os.path.join(tmp, "pomodoro-xfce-ui")
            with open(fake_ui, "w", encoding="utf-8") as f:
                f.write("#!/usr/bin/env python3\n")
            old_override = os.environ.pop("POMODORO_XFCE_BIN", None)
            try:
                self.assertEqual(ui.resolve_backend_bin(fake_ui), good)
            finally:
                if old_override is not None:
                    os.environ["POMODORO_XFCE_BIN"] = old_override

            # Binary inside a world-writable parent directory must be rejected.
            ww_dir = os.path.join(tmp, "world_writable")
            os.mkdir(ww_dir)
            os.chmod(ww_dir, 0o777)
            ww_bin = os.path.join(ww_dir, "pomodoro-xfce")
            with open(ww_bin, "w", encoding="utf-8") as f:
                f.write("#!/bin/sh\n")
            os.chmod(ww_bin, 0o755)
            self.assertFalse(ui.is_safe_executable(ww_bin))


if __name__ == "__main__":
    unittest.main()
