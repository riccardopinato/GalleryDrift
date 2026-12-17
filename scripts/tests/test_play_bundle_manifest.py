"""Source-only regressions; no Android build, dispatch or production key."""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from verify_play_bundle_manifest import verify

def xml(code, package="com.riccardopinato.gallerydrift", target="36"):
    return ('<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
            f'package="{package}" android:versionCode="{code}">'
            f'<uses-sdk android:targetSdkVersion="{target}"/></manifest>')

class ManifestTest(unittest.TestCase):
    def test_strictly_monotonic(self):
        verify(xml(2008), 2008, 2007)
        verify(xml(3010), 3010, 3009)
        for actual, expected, floor in [(7, 7, 7), (2007, 2007, 2007),
                                        (2008, 2009, 2007), (2008, 2008, 2008),
                                        (2100000001, 2100000001, 2007)]:
            with self.subTest(actual=actual, floor=floor):
                with self.assertRaises(ValueError):
                    verify(xml(actual), expected, floor)

    def test_fixed_package_and_sdk(self):
        for manifest in (xml(2008, package="com.example.gallery"), xml(2008, target="35")):
            with self.assertRaises(ValueError):
                verify(manifest, 2008, 2007)

    def test_workflow_is_manual_main_exact_ref_with_separate_artifacts(self):
        workflow = (ROOT / ".github/workflows/release-signed.yml").read_text()
        trigger = workflow.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertIn("workflow_dispatch:", trigger)
        self.assertNotIn("  push:", trigger)
        self.assertNotIn("  pull_request:", trigger)
        self.assertIn("github.ref == 'refs/heads/main'", workflow)
        self.assertIn('"$EXPECTED_SHA" == "$GITHUB_SHA"', workflow)
        self.assertLess(workflow.index("Validate authorized ref"), workflow.index("Restore private keystore"))
        self.assertIn("(( OWNER_FLOOR >= 2007 && AAB_CODE > OWNER_FLOOR", workflow)
        self.assertIn("java scripts/VerifyBundleSigning.java", workflow)
        self.assertIn("bundletool-all-1.18.3.jar", workflow)
        self.assertIn("sha256sum --check", workflow)
        self.assertNotIn("upload-google-play", workflow)
