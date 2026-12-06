#!/usr/bin/env python3
"""Offline release-metadata/documentation checks. No runtime state or network access."""
import json
from pathlib import Path
import re
import tomllib
import unittest
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]


class MetadataTest(unittest.TestCase):
    def test_project_versions_agree(self):
        cargo = tomllib.loads((ROOT / "Cargo.toml").read_text())
        lock = tomllib.loads((ROOT / "Cargo.lock").read_text())
        manifest = json.loads((ROOT / "manifest.json").read_text())
        packages = [p for p in lock["package"] if p["name"] == cargo["package"]["name"]]
        self.assertEqual(len(packages), 1)
        self.assertEqual(cargo["package"]["version"], packages[0]["version"])
        # A fourth plugin version component can mark a packaging revision
        # without changing the bundled helper's Cargo version.
        plugin_version = re.sub(r"^(\d+\.\d+\.\d+)\.[1-9]\d*$", r"\1", manifest["version"])
        self.assertEqual(cargo["package"]["version"], plugin_version)

    def test_current_version_is_documented(self):
        version = json.loads((ROOT / "manifest.json").read_text())["version"]
        self.assertIn(f"**v{version} ·", (ROOT / "README.md").read_text())
        self.assertIn(f"## {version} —", (ROOT / "CHANGELOG.md").read_text())
        if "-stage." in version:
            self.assertRegex(version, r"^\d+\.\d+\.\d+-stage\.[1-9]\d*$")
            self.assertIn(f"`{version}`", (ROOT / "docs/staging.md").read_text())

    def test_relative_document_links_exist_and_stay_inside_repository(self):
        documents = [*ROOT.glob("*.md"), *ROOT.joinpath("docs").rglob("*.md")]
        for document in documents:
            for href in re.findall(r"\]\(([^)]+)\)", document.read_text()):
                parsed = urlsplit(href)
                if parsed.scheme or parsed.netloc or not parsed.path:
                    continue
                target = (document.parent / unquote(parsed.path)).resolve()
                with self.subTest(document=str(document.relative_to(ROOT)), link=href):
                    self.assertTrue(target.is_relative_to(ROOT), "link escapes the source tree")
                    self.assertTrue(target.exists(), "missing local document or source file")


if __name__ == "__main__":
    unittest.main()
