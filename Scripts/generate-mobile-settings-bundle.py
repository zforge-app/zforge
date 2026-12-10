#!/usr/bin/env python3
"""Generates ZforgeMobile/Settings.bundle, Zforge's page in the iOS Settings app.

The page is a static property list (iOS has no API for apps to build it at run time). Its
titles come from the String Catalog, so the 21 languages stay those of the app, and the
acknowledgments come from the license files the Mac app ships. Run it after changing either:

    Scripts/generate-mobile-settings-bundle.py           # write the bundle
    Scripts/generate-mobile-settings-bundle.py --check   # fail if the bundle is out of date
"""
import json
import plistlib
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Zforge/Localizable.xcstrings"
LICENSES = ROOT / "Zforge/Resources/ThirdPartyLicenses"
BUNDLE = ROOT / "ZforgeMobile/Settings.bundle"

# Components linked into the iOS app (the Mac's MCP, EventSource and swift-log/system
# packages are not), with their license files in the order shown.
COMPONENTS = [
    ("Zforge", ["Zforge-LICENSE.txt"]),
    ("7-Zip", ["7-Zip-License.txt", "7-Zip-LGPL.txt", "7-Zip-unRAR.txt"]),
]

FORGET_FOOTER = ("Zforge asks once for each folder it writes into. Turn this on to revoke every folder; "
                 "Zforge asks again the next time it writes there.")


def root_specifiers():
    return [
        {"Type": "PSGroupSpecifier"},
        {"Type": "PSMultiValueSpecifier", "Title": "Archives from Other Apps", "Key": "mobile.openFromOtherApps",
         "DefaultValue": "open", "Values": ["ask", "open", "extract"],
         "Titles": ["Ask Each Time", "Open in Zforge", "Extract"]},
        {"Type": "PSMultiValueSpecifier", "Title": "Extract To", "Key": "mobile.extractTo",
         "DefaultValue": "nextToArchive", "Values": ["nextToArchive", "ask"],
         "Titles": ["Next to the Archive", "Ask Each Time"]},
        {"Type": "PSToggleSwitchSpecifier", "Title": "Show hidden files", "Key": "mobile.showHiddenFiles",
         "DefaultValue": False},
        {"Type": "PSGroupSpecifier", "Title": "Allowed Folders", "FooterText": FORGET_FOOTER},
        {"Type": "PSToggleSwitchSpecifier", "Title": "Forget Allowed Folders", "Key": "mobile.forgetAllowedFolders",
         "DefaultValue": False},
        {"Type": "PSGroupSpecifier"},
        {"Type": "PSTitleValueSpecifier", "Title": "Version", "Key": "mobile.version", "DefaultValue": ""},
        {"Type": "PSChildPaneSpecifier", "Title": "Acknowledgments", "File": "Acknowledgments"},
    ]


def localizable_titles():
    titles = set()
    for spec in root_specifiers():
        titles.update(t for t in [spec.get("Title"), spec.get("FooterText")] if t)
        titles.update(spec.get("Titles", []))
    return sorted(titles)


def strings_file(language, catalog):
    lines = []
    for key in localizable_titles():
        entry = catalog.get(key)
        if entry is None:
            raise SystemExit(f"error: “{key}” is not in the String Catalog")
        unit = entry.get("localizations", {}).get(language, {}).get("stringUnit")
        if unit is None:
            raise SystemExit(f"error: “{key}” has no {language} translation in the String Catalog")
        lines.append(f"{json.dumps(key, ensure_ascii=False)} = {json.dumps(unit['value'], ensure_ascii=False)};")
    return "\n".join(lines) + "\n"


def write_bundle(target):
    catalog_json = json.loads(CATALOG.read_text(encoding="utf-8"))
    catalog = catalog_json["strings"]
    languages = sorted(catalog["Version"]["localizations"].keys())
    target.mkdir(parents=True)
    plist = lambda specifiers: plistlib.dumps({"StringsTable": "Root", "PreferenceSpecifiers": specifiers}, sort_keys=False)
    (target / "Root.plist").write_bytes(plist(root_specifiers()))
    panes = [{"Type": "PSChildPaneSpecifier", "Title": name, "File": f"License-{name}"} for name, _ in COMPONENTS]
    (target / "Acknowledgments.plist").write_bytes(plistlib.dumps({"PreferenceSpecifiers": panes}, sort_keys=False))
    for name, files in COMPONENTS:
        groups = [{"Type": "PSGroupSpecifier", "FooterText": license_text(LICENSES / file)} for file in files]
        (target / f"License-{name}.plist").write_bytes(plistlib.dumps({"PreferenceSpecifiers": groups}, sort_keys=False))
    for language in languages:
        folder = target / f"{language}.lproj"
        folder.mkdir()
        (folder / "Root.strings").write_text(strings_file(language, catalog), encoding="utf-8")


def license_text(path):
    """The license as plain text; property lists refuse control characters such as the LGPL's page breaks."""
    text = path.read_text(encoding="utf-8").replace("\r\n", "\n")
    return "".join(ch for ch in text if ch in "\n\t" or ord(ch) >= 32).strip()


def snapshot(folder):
    return {str(p.relative_to(folder)): p.read_bytes() for p in sorted(folder.rglob("*")) if p.is_file()}


def main():
    with tempfile.TemporaryDirectory() as scratch:
        fresh = Path(scratch) / "Settings.bundle"
        write_bundle(fresh)
        if "--check" in sys.argv:
            if not BUNDLE.exists() or snapshot(fresh) != snapshot(BUNDLE):
                print("error: ZforgeMobile/Settings.bundle is out of date; run Scripts/generate-mobile-settings-bundle.py")
                return 1
            print("Settings.bundle is up to date")
            return 0
        if BUNDLE.exists():
            shutil.rmtree(BUNDLE)
        shutil.copytree(fresh, BUNDLE)
        print(f"wrote {BUNDLE.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
