#!/usr/bin/env python3
"""Verify package, SDK and version on the decoded AAB base manifest."""
import argparse
from pathlib import Path
import xml.etree.ElementTree as ET

ANDROID = "{http://schemas.android.com/apk/res/android}"
HISTORIC_ARM64_CODE = 2007
MAX_PLAY_CODE = 2100000000

def verify(xml: str, expected: int, published_floor: int) -> None:
    root = ET.fromstring(xml)
    sdk = root.find("uses-sdk")
    if root.tag != "manifest" or root.get("package") != "com.riccardopinato.gallerydrift":
        raise ValueError("Gallery Drift package identity mismatch")
    if sdk is None or sdk.get(ANDROID + "targetSdkVersion") != "36":
        raise ValueError("Expected reviewed Android target SDK 36")
    actual = int(root.attrib[ANDROID + "versionCode"])
    if actual != expected or not max(published_floor, HISTORIC_ARM64_CODE) < actual <= MAX_PLAY_CODE:
        raise ValueError("Unexpected or non-monotonic bundle version code")

if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("manifest", type=Path)
    cli.add_argument("--expected-code", required=True, type=int)
    cli.add_argument("--confirmed-code-floor", required=True, type=int)
    args = cli.parse_args()
    verify(args.manifest.read_text(encoding="utf-8"), args.expected_code, args.confirmed_code_floor)
    print("BUNDLE_MANIFEST_IDENTITY_VERIFIED")
