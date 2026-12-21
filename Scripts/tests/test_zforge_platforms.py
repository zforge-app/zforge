"""Tests for Scripts/zforge_platforms.py: the iOS targets' membership read from the project and
which platforms build a changed path (ZF-108).

Run: python3 -m unittest discover -s Scripts/tests -v
"""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import zforge_platforms as platforms  # noqa: E402

PROJECT = """
/* Begin PBXFileSystemSynchronizedBuildFileExceptionSet section */
\t\tA1 /* Exceptions for "Zforge" folder in "Zforge" target */ = {
\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
\t\t\tmembershipExceptions = (
\t\t\t\tInfo.plist,
\t\t\t);
\t\t\ttarget = T1 /* Zforge */;
\t\t};
\t\tD1 /* Exceptions for "ZforgeMobile" folder in "ZforgeMobile" target */ = {
\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
\t\t\tmembershipExceptions = (
\t\t\t\tInfo.plist,
\t\t\t);
\t\t\ttarget = T2 /* ZforgeMobile */;
\t\t};
\t\tD2 /* Exceptions for "Zforge" folder in "ZforgeMobile" target */ = {
\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
\t\t\tmembershipExceptions = (
\t\t\t\tAssets.xcassets,
\t\t\t\tServices/ArchiveEngine.swift,
\t\t\t\t"Services/Name With Spaces.swift",
\t\t\t);
\t\t\ttarget = T2 /* ZforgeMobile */;
\t\t};
\t\tD3 /* Exceptions for "ZforgeTests" folder in "ZforgeMobileTests" target */ = {
\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
\t\t\tmembershipExceptions = (
\t\t\t\tMobileOnlyTests.swift,
\t\t\t\tSharedTests.swift,
\t\t\t);
\t\t\ttarget = T3 /* ZforgeMobileTests */;
\t\t};
/* End PBXFileSystemSynchronizedBuildFileExceptionSet section */
"""


class MembershipTests(unittest.TestCase):
    def test_only_the_files_the_ios_targets_take_from_other_folders_are_members(self):
        self.assertEqual(platforms.ios_members(PROJECT), {
            "Zforge/Assets.xcassets", "Zforge/Services/ArchiveEngine.swift",
            "Zforge/Services/Name With Spaces.swift",
            "ZforgeTests/MobileOnlyTests.swift", "ZforgeTests/SharedTests.swift"})

    def test_the_versioned_project_lists_the_shared_engine(self):
        members = platforms.load_ios_members(Path(__file__).resolve().parent.parent.parent)
        self.assertIn("Zforge/Services/ArchiveEngine.swift", members)
        self.assertNotIn("ZforgeMobile/Info.plist", members)


class PlatformTests(unittest.TestCase):
    def setUp(self):
        self.members = platforms.ios_members(PROJECT)
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "ZforgeTests").mkdir()
        (self.root / "ZforgeTests/MobileOnlyTests.swift").write_text("// Header\n\n#if os(iOS)\nimport UIKit\n#endif\n")
        (self.root / "ZforgeTests/SharedTests.swift").write_text("import Testing\n")

    def platforms_of(self, path):
        return platforms.platforms(path, self.members, self.root)

    def test_ios_folders_build_only_on_ios(self):
        self.assertEqual(self.platforms_of("ZforgeMobile/MobileAppModel.swift"), {platforms.IOS})
        self.assertEqual(self.platforms_of("ZforgeMobileUITests/ZforgeMobileUITests.swift"), {platforms.IOS})
        self.assertEqual(self.platforms_of("ZforgeMobile/Info.plist"), {platforms.IOS})

    def test_members_build_on_both_and_files_and_folders_match(self):
        self.assertEqual(self.platforms_of("Zforge/Services/ArchiveEngine.swift"), {platforms.MACOS, platforms.IOS})
        self.assertEqual(self.platforms_of("Zforge/Assets.xcassets/AppIcon.appiconset/Contents.json"),
                         {platforms.MACOS, platforms.IOS})
        self.assertEqual(self.platforms_of("Zforge/Services/ArchiveEngineHelpers.swift"), {platforms.MACOS},
                         "a name that only starts like a member is not one")

    def test_a_shared_test_file_wrapped_in_an_ios_condition_builds_only_on_ios(self):
        self.assertEqual(self.platforms_of("ZforgeTests/MobileOnlyTests.swift"), {platforms.IOS})
        self.assertEqual(self.platforms_of("ZforgeTests/SharedTests.swift"), {platforms.MACOS, platforms.IOS})

    def test_other_app_files_build_only_on_macos(self):
        self.assertEqual(self.platforms_of("Zforge/Views/ContentView.swift"), {platforms.MACOS})
        self.assertEqual(self.platforms_of("ZforgeFinderExtension/FinderSync.swift"), {platforms.MACOS})

    def test_the_project_and_build_support_build_on_both_and_each_scheme_on_its_platform(self):
        self.assertEqual(self.platforms_of("Zforge.xcodeproj/project.pbxproj"), {platforms.MACOS, platforms.IOS})
        self.assertEqual(self.platforms_of("BuildSupport/SevenZip/build.sh"), {platforms.MACOS, platforms.IOS})
        self.assertEqual(self.platforms_of("Zforge.xcodeproj/xcshareddata/xcschemes/ZforgeMobile.xcscheme"),
                         {platforms.IOS})
        self.assertEqual(self.platforms_of("Zforge.xcodeproj/xcshareddata/xcschemes/Zforge.xcscheme"),
                         {platforms.MACOS})

    def test_paths_no_build_reads_have_no_platform(self):
        for path in ["TASKS.md", "Documentation/Requirements/CURRENT-STATE.md", "Scripts/affected-tests.py",
                     "TestPlans/ui-impact.json", "ZforgeSnapshots/a.png"]:
            self.assertEqual(self.platforms_of(path), set(), path)
        self.assertEqual(platforms.affected_platforms(["TASKS.md", "ZforgeMobile/DuoFold.swift"], self.members),
                         {platforms.IOS})


if __name__ == "__main__":
    unittest.main()
