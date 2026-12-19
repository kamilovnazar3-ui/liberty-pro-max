"""Transfer-plan regressions; no Apple device or game installation required."""
import importlib.util
import os
from pathlib import Path
import tempfile
import contextlib
import io
import subprocess
from types import SimpleNamespace
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "ios_push_game", Path(__file__).resolve().parents[1] / "tools/ios_push_game.py"
)
upload = importlib.util.module_from_spec(spec)
spec.loader.exec_module(upload)


class TransferPlanTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)

    def plan(self, relative):
        return list(upload.plan(self.root, relative))

    def test_empty_directory_is_skipped(self):
        (self.root / "empty").mkdir()
        self.assertEqual(self.plan("empty"), [])

    def test_empty_directory_tree_is_skipped(self):
        (self.root / "empty/nested/leaf").mkdir(parents=True)
        self.assertEqual(self.plan("empty"), [])

    def test_zero_byte_file_is_preserved(self):
        (self.root / "zero").touch()
        self.assertEqual(self.plan("zero"), [("zero", 0)])

    def test_directory_with_zero_byte_file_is_preserved(self):
        (self.root / "data/nested").mkdir(parents=True)
        (self.root / "data/nested/zero").touch()
        self.assertEqual(self.plan("data"), [("data", 0)])

    def test_symlink_to_directory_with_zero_byte_file_is_preserved(self):
        (self.root / "target").mkdir()
        (self.root / "target/zero").touch()
        (self.root / "link").symlink_to(self.root / "target", target_is_directory=True)
        self.assertEqual(self.plan("link"), [("link", 0)])

    def test_symlink_directory_cycle_does_not_loop(self):
        (self.root / "game").mkdir()
        (self.root / "game/data").write_bytes(b"game")
        (self.root / "game/loop").symlink_to(self.root / "game", target_is_directory=True)
        self.assertTrue(upload.has_files(self.root / "game"))
        self.assertEqual(upload.size_of(self.root / "game"), 4)
        with patch.object(upload, "CHUNK", 1):
            self.assertEqual(self.plan("game"), [("game/data", 4)])

    @unittest.skipIf(os.geteuid() == 0, "root reads any directory")
    def test_unreadable_directory_is_an_error_not_empty(self):
        locked = self.root / "data/locked"
        locked.mkdir(parents=True)
        (locked / "content").write_bytes(b"game")
        locked.chmod(0)
        self.addCleanup(locked.chmod, 0o700)
        with self.assertRaises(PermissionError):
            self.plan("data")

    @unittest.skipIf(os.geteuid() == 0, "root reads any directory")
    def test_unreadable_directory_beside_files_is_an_error(self):
        (self.root / "data").mkdir()
        (self.root / "data/content").write_bytes(b"game")
        locked = self.root / "data/locked"
        locked.mkdir()
        (locked / "more").write_bytes(b"game")
        locked.chmod(0)
        self.addCleanup(locked.chmod, 0o700)
        with self.assertRaises(PermissionError):
            self.plan("data")
        # A folder over CHUNK is split: still an error, not a raw one in listdir.
        with patch.object(upload, "CHUNK", 2), self.assertRaises(PermissionError):
            self.plan("data")
        with self.assertRaises(PermissionError):
            upload.size_of(self.root / "data")

    def test_chunked_plan_skips_empty_tree_and_preserves_other_files(self):
        (self.root / "pc/data/face/nested").mkdir(parents=True)
        (self.root / "pc/data/zero").touch()
        (self.root / "pc/data/content").write_bytes(b"game")
        with patch.object(upload, "CHUNK", 4):
            self.assertEqual(self.plan("pc"), [
                ("pc/data/content", 4), ("pc/data/zero", 0)
            ])

    def test_validate_rejects_missing_executable(self):
        (self.root / "common").mkdir()
        (self.root / "common/data").write_bytes(b"game")
        (self.root / "pc").mkdir()
        (self.root / "pc/data").write_bytes(b"game")
        with self.assertRaisesRegex(ValueError, "GTAIV.exe"):
            upload.validate_game_install(str(self.root))

    def test_validate_rejects_empty_executable(self):
        (self.root / "GTAIV.exe").touch()
        (self.root / "common/data").parent.mkdir(parents=True)
        (self.root / "common/data").write_bytes(b"game")
        (self.root / "pc/data").parent.mkdir(parents=True)
        (self.root / "pc/data").write_bytes(b"game")
        with self.assertRaisesRegex(ValueError, "empty"):
            upload.validate_game_install(str(self.root))

    def test_validate_rejects_missing_required_directory(self):
        (self.root / "GTAIV.exe").write_bytes(b"game")
        (self.root / "common/data").parent.mkdir(parents=True)
        (self.root / "common/data").write_bytes(b"game")
        with self.assertRaisesRegex(ValueError, "pc/"):
            upload.validate_game_install(str(self.root))

    def test_validate_rejects_empty_required_directory(self):
        (self.root / "GTAIV.exe").write_bytes(b"game")
        (self.root / "common/data").parent.mkdir(parents=True)
        (self.root / "common/data").write_bytes(b"game")
        (self.root / "pc").mkdir()
        with self.assertRaisesRegex(ValueError, "pc/"):
            upload.validate_game_install(str(self.root))

    def run_transfer(self, fail=False):
        (self.root / "GTAIV.exe").write_bytes(b"game")
        for name in ("common", "pc"):
            (self.root / name / "data").parent.mkdir(parents=True)
            (self.root / name / "data").write_bytes(b"game data")
        events = []

        def copy(command, **kwargs):
            source = Path(command[command.index("--source") + 1])
            destination = command[command.index("--destination") + 1]
            if destination.endswith("/.gtaiv-transfer-status"):
                events.append(source.read_text().strip())
                return subprocess.CompletedProcess(command, 0, "", "")
            events.append("payload")
            return subprocess.CompletedProcess(command, 1 if fail else 0, "", "copy failed" if fail else "")

        with patch.object(upload.sys, "argv", ["ios_push_game.py", str(self.root), "device", "app"]), \
             patch.dict(os.environ, {"STATE": str(self.root / "state"), "DEST": "Library/Caches/game", "PARALLEL": "1"}), \
             patch.object(upload.shutil, "disk_usage", return_value=SimpleNamespace(free=1 << 40)), \
             patch.object(upload.subprocess, "run", side_effect=copy), \
             contextlib.redirect_stdout(io.StringIO()):
            if fail:
                with self.assertRaises(SystemExit):
                    upload.main()
            else:
                upload.main()
        return events

    def test_transfer_marks_ready_only_after_payload(self):
        self.assertEqual(self.run_transfer(), ["copying", "payload", "payload", "payload", "ready"])

    def test_failed_transfer_leaves_play_blocked(self):
        self.assertEqual(self.run_transfer(fail=True), ["copying", "payload"])


if __name__ == "__main__":
    unittest.main()
