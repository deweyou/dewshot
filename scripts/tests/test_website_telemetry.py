import plistlib
import runpy
import tempfile
import unittest
from pathlib import Path


package = runpy.run_path(str(Path(__file__).parents[1] / "package-telemetry.py"))["package"]


class WebsiteTelemetryTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.output = self.root / "output"
        self.output.mkdir()
        self.analytics = self.root / "GoogleService-production.plist"
        self.sentry = self.root / "sentry-production.txt"
        self.analytics.write_bytes(plistlib.dumps({
            "PROJECT_ID": "dewshot-58af1", "BUNDLE_ID": "dev.deweyou.dewshot", "GOOGLE_APP_ID": "example"
        }))
        self.sentry.write_text("https://public@example.com/4512484791615488")

    def test_only_production_is_required_and_bundled(self):
        package(self.root, self.output, "website")
        self.assertEqual({item.name for item in self.output.iterdir()}, {self.analytics.name, self.sentry.name})
        with self.assertRaises(FileNotFoundError):
            package(self.root, self.output, "production")

    def test_missing_dsn_aborts_before_copy(self):
        self.sentry.unlink()
        with self.assertRaises(FileNotFoundError):
            package(self.root, self.output, "website")
        self.assertFalse(list(self.output.iterdir()))

    def test_wrong_projects_rejected(self):
        self.sentry.write_text("https://public@example.com/4512484812324864")
        with self.assertRaisesRegex(ValueError, "Sentry"):
            package(self.root, self.output, "website")
        options = plistlib.loads(self.analytics.read_bytes())
        options["PROJECT_ID"] = "dewshot-dev"
        self.analytics.write_bytes(plistlib.dumps(options))
        with self.assertRaisesRegex(ValueError, "Analytics"):
            package(self.root, self.output, "website")
