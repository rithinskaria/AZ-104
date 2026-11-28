"""Offline guard tests. No block devices, SSH, Azure, mounts or mkfs are touched."""
import ast
import importlib.util
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.dont_write_bytecode = True
SAMPLE = Path(__file__).resolve().parents[1] / "samples/data-disk.py"
SPEC = importlib.util.spec_from_file_location("disk_lab", SAMPLE)
disk = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(disk)


class DiskSafetyTests(unittest.TestCase):
    def blank(self):
        return {"size": 8 * disk.GIB, "fstype": None, "mountpoints": [None]}

    def test_only_exact_blank_eight_gib_passes(self):
        disk.assert_blank(self.blank(), "")
        for change in (
            {"size": 16 * disk.GIB}, {"fstype": "ext4"},
            {"mountpoints": ["/"]}, {"children": [{"type": "part"}]}
        ):
            with self.subTest(change=change), self.assertRaises(disk.SafetyError):
                disk.assert_blank(dict(self.blank(), **change), "")
        with self.assertRaises(disk.SafetyError):
            disk.assert_blank(self.blank(), "gpt")

    def test_format_requires_explicit_consent_and_lun_zero(self):
        with patch.object(disk, "resolve_device") as resolve:
            for lun, consent in ((1, True), (0, False), (2, False)):
                with self.assertRaises(disk.SafetyError):
                    disk.initialize(lun, "expected-data", consent)
            resolve.assert_not_called()

    def test_recovery_rejects_lun_zero_before_any_io(self):
        with patch.object(disk, "read_state") as state:
            with self.assertRaises(disk.SafetyError):
                disk.recovery_device(0, "recovered")
            state.assert_not_called()

    def test_recovery_rejects_live_disk_name(self):
        with patch.object(disk, "read_state", return_value={"dataDiskName": "live"}), \
                patch.object(disk, "resolve_device") as resolve:
            with self.assertRaises(disk.SafetyError):
                disk.recovery_device(1, "live")
            resolve.assert_not_called()

    def test_missing_azure_lun_link_blocks_without_guessing(self):
        with patch.object(disk, "metadata_disk", return_value={}), \
                patch.object(disk.Path, "is_symlink", return_value=False), \
                patch.object(disk, "command") as command:
            with self.assertRaises(disk.SafetyError):
                disk.resolve_device(0, "live")
            command.assert_not_called()

    def test_os_ancestor_blocks_before_disk_changes(self):
        # Match the host's path spelling, including Windows backslashes. These
        # mocked guest paths are never accessed or mounted on the test host.
        device = Path("/dev/test-only")
        with patch.object(disk, "metadata_disk", return_value={}), \
                patch.object(disk.Path, "is_symlink", return_value=True), \
                patch.object(disk.Path, "resolve", return_value=device), \
                patch.object(disk.Path, "stat") as status, \
                patch.object(disk.stat, "S_ISBLK", return_value=True), \
                patch.object(disk, "tree_for", return_value={"type": "disk"}), \
                patch.object(disk, "root_device", return_value="/dev/test-only1"), \
                patch.object(disk, "command", return_value="/dev/test-only1"), \
                patch.object(disk, "ancestors", return_value={str(device)}):
            status.return_value.st_mode = 0
            with self.assertRaisesRegex(disk.SafetyError, "OS filesystem"):
                disk.resolve_device(0, "live")

    def test_root_mapping_does_not_depend_on_dev_root_alias(self):
        with patch.object(disk, "command", return_value="8:1"), \
                patch.object(disk.Path, "exists", return_value=True), \
                patch.object(disk.Path, "resolve", return_value=Path("/sys/devices/block/test-os/test-os1")):
            self.assertEqual(disk.root_device(), "/dev/test-os1")

    def test_only_initialize_can_call_mkfs(self):
        source = SAMPLE.read_text(encoding="utf-8")
        tree = ast.parse(source)
        callers = []
        for function in (n for n in tree.body if isinstance(n, ast.FunctionDef)):
            for node in ast.walk(function):
                if isinstance(node, ast.Call) and node.args and \
                        isinstance(node.args[0], ast.Constant) and node.args[0].value == "mkfs.ext4":
                    callers.append(function.name)
        self.assertEqual(callers, ["initialize"])
        self.assertIn('options="ro,noload"', source)
        self.assertNotIn("/dev/sdc", source.replace("# Equivalent to readlink -f; no /dev/sdc guess.", ""))


if __name__ == "__main__":
    unittest.main()
