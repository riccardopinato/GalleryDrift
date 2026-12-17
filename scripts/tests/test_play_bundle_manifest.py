"""Source-only regressions; no Android build, dispatch or production key."""
import os
import subprocess
import sys
import textwrap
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


    def test_play_upload_fingerprint_gate_runs_before_signing(self):
        workflow = (ROOT / ".github/workflows/release-signed.yml").read_text()
        block = workflow.split("Validate authorized ref", 1)[1]
        setup = block.split("      - uses: actions/checkout@", 1)[0]
        self.assertIn("CONSOLE_UPLOAD_CERT_SHA256: ${{ inputs.play_upload_cert_sha256 }}", setup)
        self.assertNotIn("secrets.", setup)
        shell = textwrap.dedent(setup.split("        run: |\n", 1)[1])
        pinned = "f40006cf22c4498e49f35737d050f65d0a0514e3ba8e946a089027aa1044399b"
        mixed = ":".join(pinned.upper()[i:i+2] for i in range(0, 64, 2))
        cases = [
            ("play-aab", pinned, True),
            ("play-aab", mixed, True),
            ("play-aab", None, False),
            ("play-aab", "", False),
            ("play-aab", "a" * 64, False),
            ("direct-apk", None, True),
        ]
        for kind, cert, allow in cases:
            with self.subTest(kind=kind, cert=cert):
                env = dict(os.environ, EXPECTED_SHA="b" * 40, GITHUB_SHA="b" * 40,
                           KIND=kind, AAB_CODE="2008", OWNER_FLOOR="2007",
                           ALLOW_PUBLIC_PLAY_AAB="true")
                env.pop("CONSOLE_UPLOAD_CERT_SHA256", None)
                if cert is not None:
                    env["CONSOLE_UPLOAD_CERT_SHA256"] = cert
                result = subprocess.run(["bash", "-c", shell], env=env, capture_output=True)
                self.assertEqual(result.returncode == 0, allow, result.stdout)


    def test_public_artifact_default_is_blocked_for_aab_only(self):
        workflow = (ROOT / ".github/workflows/release-signed.yml").read_text()
        setup = workflow.split("Validate authorized ref", 1)[1].split(
            "      - uses: actions/checkout@", 1)[0]
        self.assertIn("ALLOW_PUBLIC_PLAY_AAB: ${{ vars.GALLERY_ALLOW_PUBLIC_PLAY_AAB_ARTIFACT }}", setup)
        shell = textwrap.dedent(setup.split("        run: |\n", 1)[1])
        for kind, permission, allow in [
            ("play-aab", "", False),
            ("play-aab", "false", False),
            ("play-aab", "yes", False),
            ("play-aab", "true", True),
            ("direct-apk", "", True),
        ]:
            with self.subTest(kind=kind, permission=permission):
                env = dict(os.environ, EXPECTED_SHA="b" * 40, GITHUB_SHA="b" * 40,
                           KIND=kind, AAB_CODE="2008", OWNER_FLOOR="2007",
                           ALLOW_PUBLIC_PLAY_AAB=permission,
                           CONSOLE_UPLOAD_CERT_SHA256=
                           "f40006cf22c4498e49f35737d050f65d0a0514e3ba8e946a089027aa1044399b")
                result = subprocess.run(["bash", "-c", shell], env=env, capture_output=True)
                self.assertEqual(result.returncode == 0, allow, result.stdout)
