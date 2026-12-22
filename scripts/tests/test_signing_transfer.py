"""Use disposable files only. Never query or change a real signing identity."""
import importlib.util
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("transfer", SCRIPTS / "signing_transfer.py")
transfer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(transfer)


class SigningTransferTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.volume = Path(temp.name)
        self.image = self.volume / "backup.dmg"

    def restore(self):
        transfer.transfer(self.image, False, "identity", "cert", "expected")

    def test_refuse_unencrypted_or_unrecognized_image(self):
        for info in ({"encrypted": False}, {}):
            with patch.object(transfer, "run", return_value=plistlib.dumps(info)) as run:
                with self.assertRaises(ValueError), transfer.mounted(self.image, b"test", True):
                    self.fail("Mounted unencrypted image")
                run.assert_called_once_with("hdiutil", "isencrypted", "-plist", self.image)

    def test_conflicting_key_stops_before_password_or_import(self):
        with patch.object(transfer, "existing_key", return_value="different"), \
                patch.object(transfer, "password") as password, self.assertRaises(ValueError):
            self.restore()
        password.assert_not_called()

    def test_missing_key_does_not_generate_replacement(self):
        with patch.object(transfer, "existing_key", return_value=None), \
                patch.object(transfer, "run") as run, self.assertRaises(ValueError):
            transfer.transfer(self.image, True, "identity", "cert", "expected")
        run.assert_called_once_with("identity", "check", "cert", "-")

    def test_reject_symlinks_before_reading_backup(self):
        (self.volume / "sparkle.key").symlink_to("/dev/null")
        with patch.object(transfer, "existing_key", return_value=None), \
                patch.object(transfer, "mounted") as mount, patch.object(transfer, "password"), \
                patch.object(transfer, "run") as run:
            mount.return_value.__enter__.return_value = self.volume
            with self.assertRaises(ValueError):
                self.restore()
            run.assert_not_called()
            mount.return_value.__exit__.assert_called_once()

    def test_invalid_sparkle_key_stops_before_identity_import(self):
        for file in ("Developer-ID.p12", "sparkle.key"):
            (self.volume / file).write_bytes(b"fixture")
        with patch.object(transfer, "existing_key", return_value=None), \
                patch.object(transfer, "mounted") as mount, patch.object(transfer, "password"), \
                patch.object(transfer, "run", side_effect=subprocess.CalledProcessError(1, "sign_update")) as run:
            mount.return_value.__enter__.return_value = self.volume
            with self.assertRaises(ValueError):
                self.restore()
            self.assertEqual(run.call_count, 1)
            self.assertIn("--verify", run.call_args.args)

    def test_backup_does_not_replace_an_existing_image(self):
        self.image.write_bytes(b"keep")
        result = subprocess.run([SCRIPTS / "backup-signing.sh", self.image], capture_output=True)
        self.assertEqual(result.returncode, 2)
        self.assertEqual(self.image.read_bytes(), b"keep")


if __name__ == "__main__":
    unittest.main()
