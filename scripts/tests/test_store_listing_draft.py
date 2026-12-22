"""Static P2 Store listing contract: structure and source markers, never Play certification."""
import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


class GalleryPlayListingDraftTest(unittest.TestCase):
    def test_declared_documents_refer_to_real_files_but_do_not_certify(self):
        manifest = json.loads((ROOT / "release-kit/manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["app"]["application_id"], "com.riccardopinato.gallerydrift")
        self.assertEqual(manifest["documents"]["store_listing"], "release-kit/PLAY_LISTING_DRAFT.md")
        self.assertEqual(manifest["documents"]["privacy_in_app"], "lib/screens/album_settings.dart")
        for key in ("store_listing", "privacy_in_app", "privacy_public", "data_safety", "play_console"):
            self.assertEqual(manifest["gates"][key]["status"], "NOT_VERIFIED")
            self.assertEqual(manifest["gates"][key]["evidence"], [])
        self.assertIsNone(manifest["links"]["privacy_policy"])

    def test_six_localized_listings_meet_basic_length_and_provenance(self):
        text = (ROOT / "release-kit/PLAY_LISTING_DRAFT.md").read_text(encoding="utf-8")
        self.assertIn("STORE_LISTING_DRAFT_ONLY", text)
        self.assertIn("NON APPROVATA", text)
        self.assertIn("google_mlkit_image_labeling", (ROOT / "pubspec.yaml").read_text(encoding="utf-8"))
        for heading, title_label, short_label in (
            ("Italiano", "Titolo", "Descrizione breve"),
            ("English", "Title", "Short description"),
            ("Français", "Titre ", "Description courte "),
            ("Español", "Título", "Descripción breve"),
            ("Deutsch", "Titel", "Kurzbeschreibung"),
            ("Português", "Título", "Descrição breve"),
        ):
            block = text.split("## " + heading + "\n", 1)[1].split("\n## ", 1)[0]
            title = re.search(r"^- " + title_label + r": (.+)$", block, flags=re.MULTILINE)
            short = re.search(r"^- " + short_label + r": (.+)$", block, flags=re.MULTILINE)
            self.assertIsNotNone(title)
            self.assertIsNotNone(short)
            self.assertLessEqual(len(title.group(1)), 30)
            self.assertLessEqual(len(short.group(1)), 80)
            self.assertGreater(len(block), 300)
            description = block.split("\n### ", 1)[1].split("\n\n", 1)[1].strip()
            self.assertGreater(len(description), 300)
            self.assertLessEqual(len(description), 4000)
        self.assertRegex(text, r"riccardopinato/GalleryDrift@[0-9a-f]{40}")

    def test_readme_does_not_repeat_stale_no_source_claim(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertNotIn("Il codice Flutter/APK non è ancora stato importato", readme)
        self.assertIn("SOURCE_IMPLEMENTED", readme)
        self.assertIn("PLAY_READY", readme)


if __name__ == "__main__":
    unittest.main()
