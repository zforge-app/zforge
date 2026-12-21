"""Unit test fixtures are created under one root (ZF-116).

The unit test host shares the app's sandbox container, whose temporary folder macOS does not
empty. Test launches delete what is older than 24 hours under `TestFixtureStorage.root()`
(`TestFixtures.root` in unit tests, `UITestFixtures.root` in UI tests), so a fixture created anywhere else in the temporary folder
would stay for good when its test stops before its cleanup.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
TEST_FOLDERS = [ROOT / "ZforgeTests", ROOT / "ZforgeUITests"]
ALLOWED = {ROOT / "ZforgeTests" / "Support" / "TestFixtures.swift",
           ROOT / "ZforgeUITests" / "UITestBundleObserver.swift"}
DIRECT_TEMPORARY_FOLDER = re.compile(r"\.temporaryDirectory\b|NSTemporaryDirectory\(")


class TestFixtureRootTests(unittest.TestCase):
    def test_unit_tests_create_fixtures_only_under_the_shared_root(self):
        offenders = []
        for path in sorted(p for folder in TEST_FOLDERS for p in folder.rglob("*.swift")):
            if path in ALLOWED:
                continue
            for number, line in enumerate(path.read_text().splitlines(), start=1):
                if DIRECT_TEMPORARY_FOLDER.search(line):
                    offenders.append(f"{path.relative_to(ROOT)}:{number}: {line.strip()}")
        self.assertEqual(offenders, [], "Use TestFixtures.root (UITestFixtures.root in UI tests) instead of the temporary folder itself")

    def test_the_check_sees_a_direct_use(self):
        self.assertTrue(DIRECT_TEMPORARY_FOLDER.search("let url = FileManager.default.temporaryDirectory"))
        self.assertTrue(DIRECT_TEMPORARY_FOLDER.search("let url = URL(fileURLWithPath: NSTemporaryDirectory())"))
        self.assertFalse(DIRECT_TEMPORARY_FOLDER.search("let directory = try temporaryDirectory()"))


if __name__ == "__main__":
    unittest.main()
