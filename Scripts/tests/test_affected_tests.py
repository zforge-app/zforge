"""Tests for Scripts/affected-tests.py: the split between offscreen and real UI tests, the lane plan,
the reading of an offscreen run summary, the location of the offscreen tool and the platform
dimension (ZF-108).

Run: python3 -m unittest discover -s Scripts/tests -v
"""
import importlib.util
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "affected-tests.py"
spec = importlib.util.spec_from_file_location("affected_tests", SCRIPT)
affected = importlib.util.module_from_spec(spec)
spec.loader.exec_module(affected)

A = "ZforgeUITests/Browser/testA"
B = "ZforgeUITests/Browser/testB"
C = "ZforgeUITests/Browser/testC"
D = "ZforgeUITests/Finder/testD"


class PartitionTests(unittest.TestCase):
    def test_real_only_tests_leave_the_offscreen_group_in_selection_order(self):
        impact = {"offscreen": {"realOnly": {D: "Finder", B: "drag and drop"}}}
        self.assertEqual(affected.partition([A, B, C, D], impact), ([A, C], [B, D]))

    def test_without_an_offscreen_section_every_test_runs_offscreen(self):
        self.assertEqual(affected.partition([A, B], {}), ([A, B], []))


class LanePlanTests(unittest.TestCase):
    def test_longest_tests_spread_over_the_lanes_first(self):
        durations = {A: 80, B: 50, C: 40, D: 10}
        # A, B and C open the three lanes; D joins the least loaded one (C, 40 s).
        self.assertEqual(affected.plan_lanes([D, C, B, A], 3, durations), [[A], [B], [C, D]])

    def test_never_more_lanes_than_tests_and_no_empty_lane(self):
        self.assertEqual(affected.plan_lanes([A, B], 3, {}), [[A], [B]])
        self.assertEqual(affected.plan_lanes([], 3, {}), [])

    def test_unknown_durations_use_the_default_and_ties_sort_by_name(self):
        plan = affected.plan_lanes([C, A, B], 2, {})
        self.assertEqual(plan, [[A, C], [B]])
        self.assertEqual(plan, affected.plan_lanes([B, C, A], 2, {}), "the plan does not depend on input order")

    def test_every_test_is_planned_exactly_once(self):
        tests = [f"ZforgeUITests/Browser/test{i}" for i in range(16)]
        plan = affected.plan_lanes(tests, 3, {t: i for i, t in enumerate(tests)})
        self.assertEqual(sorted(t for lane in plan for t in lane), sorted(tests))
        self.assertEqual(len(plan), 3)


class OutcomeTests(unittest.TestCase):
    def test_cases_map_back_to_their_lane_tests(self):
        plan = [[A, C], [B]]
        summary = {"results": [{"lane": 1, "cases": [["testA", "passed", "3.1"], ["testC", "failed", "9.0"]]},
                               {"lane": 2, "cases": [["testB", "passed", "4.0"]]}]}
        self.assertEqual(affected.lane_outcomes(summary, plan), {A: "passed", C: "failed", B: "passed"})

    def test_a_test_without_a_case_did_not_run(self):
        plan = [[A], [B]]
        summary = {"results": [{"lane": 1, "cases": [["testA", "passed", "3.1"]]}]}
        self.assertEqual(affected.lane_outcomes(summary, plan), {A: "passed", B: "not run"})

    def test_an_aborted_run_leaves_every_test_not_run(self):
        self.assertEqual(affected.lane_outcomes({"error": "screen locked"}, [[A, B]]), {A: "not run", B: "not run"})


class LocateToolTests(unittest.TestCase):
    """The offscreen tool is a sibling of the main checkout; a linked worktree elsewhere still finds it."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        base = Path(self.temp.name).resolve()
        self.main = base / "dev" / "Zforge"
        self.main.mkdir(parents=True)
        self.git("init", "-q")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.com",
                 "commit", "-q", "--allow-empty", "-m", "Initial commit")
        self.worktree = base / "worktrees" / "Zforge" / "linked"
        self.git("worktree", "add", "-q", "--detach", str(self.worktree))

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.main, check=True, capture_output=True)

    def make_tool(self, parent):
        tool = parent / affected.XCUISIM_NAME
        (tool / "Scripts").mkdir(parents=True)
        (tool / "Scripts" / "run-lanes.py").write_text("")
        return tool

    def test_a_linked_worktree_finds_the_tool_next_to_the_main_checkout(self):
        tool = self.make_tool(self.main.parent)
        self.assertEqual(affected.locate_xcuisim(self.worktree, {}), tool)

    def test_the_main_checkout_finds_its_sibling_tool(self):
        tool = self.make_tool(self.main.parent)
        self.assertEqual(affected.locate_xcuisim(self.main, {}), tool)

    def test_a_tool_next_to_the_worktree_comes_before_the_main_checkout_one(self):
        self.make_tool(self.main.parent)
        tool = self.make_tool(self.worktree.parent)
        self.assertEqual(affected.locate_xcuisim(self.worktree, {}), tool)

    def test_the_environment_variable_overrides_every_sibling(self):
        self.make_tool(self.main.parent)
        explicit = Path(self.temp.name) / "elsewhere"
        self.assertEqual(affected.locate_xcuisim(self.worktree, {"ZFORGE_XCUISIM": str(explicit)}), explicit)

    def test_without_a_tool_the_report_names_every_place_searched(self):
        location = affected.locate_xcuisim(self.worktree, {})
        self.assertEqual(location, self.worktree.parent / affected.XCUISIM_NAME)
        message = affected.xcuisim_missing(location, affected.xcuisim_candidates(self.worktree))
        self.assertIn(str(self.worktree.parent / affected.XCUISIM_NAME), message)
        self.assertIn(str(self.main.parent / affected.XCUISIM_NAME), message)

    def test_outside_a_git_checkout_only_the_sibling_is_searched(self):
        plain = Path(self.temp.name).resolve() / "plain" / "Zforge"
        plain.mkdir(parents=True)
        self.assertEqual(affected.xcuisim_candidates(plain), [plain.parent / affected.XCUISIM_NAME])


class OffscreenRunTests(unittest.TestCase):
    def test_each_checkout_builds_into_its_own_directory(self):
        main = affected.offscreen_build_dir(Path("/dev/Zforge"), "/work")
        worktree = affected.offscreen_build_dir(Path("/worktrees/Zforge/t3-1234"), "/work")
        self.assertNotEqual(main, worktree)
        self.assertEqual(worktree.parent, Path("/work/builds"))
        self.assertTrue(worktree.name.startswith("zforge-affected-t3-1234-"), worktree.name)

    def test_a_worktree_named_like_the_main_checkout_still_builds_apart(self):
        # T3 worktrees end in the repository's own folder name (2026-12-15: a shared directory
        # kept a stale xctestrun of the main checkout and broke the lanes).
        main = affected.offscreen_build_dir(Path("/dev/zforge/Zforge"), "/work")
        worktree = affected.offscreen_build_dir(Path("/.t3/worktrees/Zforge/branch/Zforge"), "/work")
        self.assertNotEqual(main, worktree)
        self.assertEqual(main, affected.offscreen_build_dir(Path("/dev/zforge/Zforge"), "/work"), "stable per path")

    def test_a_checkout_path_typed_in_another_case_builds_into_the_same_directory(self):
        # macOS volumes ignore case: git lists …/worktrees/zforge/… where a shell may say …/Zforge/….
        self.assertEqual(affected.offscreen_build_dir(Path("/.t3/worktrees/zforge/branch/Zforge"), "/work"),
                         affected.offscreen_build_dir(Path("/.t3/worktrees/Zforge/branch/Zforge"), "/work"))

    def test_the_offscreen_build_gathers_no_code_coverage(self):
        command = affected.offscreen_build_command(Path("/tool"), Path("/work/builds/zforge-affected-x"))
        self.assertEqual(command[:2], ["/tool/Scripts/build-for-testing.sh", "/work/builds/zforge-affected-x"])
        self.assertEqual(command[command.index("-enableCodeCoverage") + 1], "NO")
        self.assertEqual(command[command.index("-testPlan") + 1], "UI-Full")

    def test_lanes_run_without_automation_mode_by_default(self):
        command = affected.lane_command(Path("/tool"), "run", "/results", "/products", [[A, C], [B]])
        self.assertEqual(command[command.index("--env") + 1], "XCUISIM_NO_AUTOMATION_MODE=1")
        self.assertEqual([command[i + 1] for i, part in enumerate(command) if part == "--lane"], [f"{A},{C}", B])

    def test_automation_mode_goes_back_to_testmanagerd(self):
        command = affected.lane_command(Path("/tool"), "run", "/results", "/products", [[A]], automation_mode=True)
        self.assertNotIn("--env", command)


IOS_EDIT = "ZforgeMobileUITests/ZforgeMobileUITests/testEditModeChecksRowsByTouchAndExtractsThem"
IOS_SETTINGS = "ZforgeMobileUITests/ZforgeMobileUITests/testZforgeButtonInTheSystemBrowserOpensZforgeSettings"
MEMBERS = {"Zforge/Services/ArchiveEngine.swift", "ZforgeTests/NativeSevenZipTests.swift"}


class PlatformSelectionTests(unittest.TestCase):
    """ZF-108: the iOS targets' paths run the iOS tests; a change only iOS builds skips macOS."""

    def test_an_ios_only_change_runs_only_the_ios_tests(self):
        files = ["ZforgeMobile/MobileSettingsView.swift"]
        self.assertEqual(affected.unit_platforms(files, MEMBERS), {"ios"})
        self.assertEqual(affected.select(files, MEMBERS), ([], []), "no macOS rule is asked about an iOS file")
        self.assertEqual(affected.select_ios(files, MEMBERS), ([IOS_SETTINGS], []))

    def test_a_shared_engine_change_runs_both_platforms(self):
        files = ["Zforge/Services/ArchiveEngine.swift"]
        self.assertEqual(affected.unit_platforms(files, MEMBERS), {"macos", "ios"})
        self.assertIn(IOS_EDIT, affected.select_ios(files, MEMBERS)[0])

    def test_documentation_keeps_running_the_macos_plan_only(self):
        self.assertEqual(affected.unit_platforms(["TASKS.md"], MEMBERS), {"macos"})
        self.assertEqual(affected.select_ios(["TASKS.md"], MEMBERS), ([], []))

    def test_an_unmapped_ios_file_selects_the_ios_smoke_tests_and_is_reported(self):
        selected, unmapped = affected.select_ios(["ZforgeMobile/Unmapped.swift"], MEMBERS)
        self.assertEqual(unmapped, ["ZforgeMobile/Unmapped.swift"])
        self.assertEqual(selected, sorted(affected.load_map()["ios"]["smoke"]))

    def test_shared_unit_tests_run_through_the_ios_unit_target_without_ui_tests(self):
        files = ["ZforgeTests/NativeSevenZipTests.swift"]
        self.assertEqual(affected.unit_platforms(files, MEMBERS), {"macos", "ios"})
        self.assertEqual(affected.select_ios(files, MEMBERS), ([], []))

    def test_the_requested_platform_overrides_the_change(self):
        self.assertEqual(affected.unit_platforms(["TASKS.md"], MEMBERS, "ios"), {"ios"})
        self.assertEqual(affected.unit_platforms(["TASKS.md"], MEMBERS, "all"), {"macos", "ios"})

    def test_the_ios_command_runs_the_unit_target_and_the_selected_ui_tests_on_each_destination(self):
        command = affected.ios_command(["platform=iOS Simulator,name=A", "platform=iOS Simulator,name=B"], [IOS_EDIT])
        self.assertEqual(command[command.index("-scheme") + 1], "ZforgeMobile")
        self.assertEqual([command[i + 1] for i, part in enumerate(command) if part == "-destination"],
                         ["platform=iOS Simulator,name=A", "platform=iOS Simulator,name=B"])
        self.assertEqual([part for part in command if part.startswith("-only-testing:")],
                         ["-only-testing:ZforgeMobileTests", f"-only-testing:{IOS_EDIT}"])


class WorkDirectoryTests(unittest.TestCase):
    """ZF-118: the tool's work directory keeps one build per live checkout and seven days of results."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.work = Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def make(self, path, mtime=None):
        path = self.work / path
        path.mkdir(parents=True, exist_ok=True)
        if mtime is not None:
            os.utime(path, (mtime, mtime))
        return path

    def test_builds_of_removed_checkouts_are_stale(self):
        live = self.make("builds/zforge-affected-t3-live")
        main = self.make("builds/zforge-affected-Zforge")
        gone = self.make("builds/zforge-affected-t3-gone")
        manual = self.make("builds/zforge-zf55-new")
        stale = affected.stale_builds(self.work / "builds", {"t3-live", "Zforge"})
        self.assertEqual(stale, [gone])
        self.assertNotIn(live, stale)
        self.assertNotIn(main, stale)
        self.assertNotIn(manual, stale, "Builds this script did not name are left alone")

    def test_results_expire_after_seven_days_by_run_date(self):
        now = time.mktime(time.strptime("20261217-120000", "%Y%m%d-%H%M%S"))
        results = self.work / "affected-results"
        recent = self.make("affected-results/affected-20261211-090000-lane1.xcresult", mtime=now - 30 * 86_400)
        old = self.make("affected-results/affected-20261209-235959-lane2.xcresult", mtime=now)
        (results / "affected-20261201-080000.json").write_text("{}")
        named_old = self.make("affected-results/zf66-repro1-lane1.xcresult", mtime=now - 8 * 86_400)
        named_recent = self.make("affected-results/zf85-rerun-lane1.xcresult", mtime=now - 86_400)
        expired = affected.expired_results(results, now)
        self.assertEqual([e.name for e in expired],
                         ["affected-20261201-080000.json", old.name, named_old.name])
        self.assertNotIn(recent, expired, "The run date counts, not the file date")
        self.assertNotIn(named_recent, expired)

    def test_without_a_work_directory_nothing_is_pruned(self):
        self.assertEqual(affected.stale_builds(self.work / "missing", set()), [])
        self.assertEqual(affected.expired_results(self.work / "missing", time.time()), [])

    def test_pruning_deletes_expired_results_and_keeps_builds_without_the_tool(self):
        now = time.time()
        old = self.make("affected-results/affected-20200101-000000-lane1.xcresult")
        (old / "Info.plist").write_text("x")
        gone = self.make("builds/zforge-affected-t3-gone")
        disposed, expired = affected.prune_work_directory(None, root=affected.ROOT, work=self.work, now=now)
        self.assertEqual(disposed, [])
        self.assertTrue(gone.exists(), "Builds are disposed of only through the tool")
        self.assertEqual(expired, [old])
        self.assertFalse(old.exists())

    def test_this_checkout_is_live(self):
        build = affected.offscreen_build_dir(affected.ROOT, self.work)
        self.assertIn(build.name[len(affected.BUILD_PREFIX):], affected.live_checkout_names(affected.ROOT))

    def test_live_checkouts_keep_their_builds_and_a_removed_one_named_alike_does_not(self):
        # Offscreen builds are named after the checkout's folder and a digest of its path, so a
        # removed worktree whose folder is named like a live one is still recognized as removed.
        live = affected.offscreen_build_dir(affected.ROOT, self.work)
        live.mkdir(parents=True)
        gone = affected.offscreen_build_dir(Path("/removed/worktrees") / affected.ROOT.name, self.work)
        gone.mkdir(parents=True)
        stale = affected.stale_builds(self.work / "builds", affected.live_checkout_names(affected.ROOT))
        self.assertEqual(stale, [gone])


class MapTests(unittest.TestCase):
    def test_the_versioned_map_is_valid(self):
        self.assertEqual(affected.check(), 0)

    def test_real_only_and_durations_cover_every_ui_test(self):
        offscreen = affected.load_map()["offscreen"]
        tests = set(affected.ui_tests())
        self.assertEqual(set(offscreen["realOnly"]) | set(offscreen["durations"]), tests,
                         "every UI test is either real-only or has a lane duration")
        self.assertFalse(set(offscreen["realOnly"]) & set(offscreen["durations"]))

    def test_every_ios_ui_test_is_reached_and_the_smoke_set_is_known(self):
        ios = affected.load_map()["ios"]
        tests = set(affected.ui_tests(affected.IOS_UI_DIR))
        self.assertTrue(tests)
        self.assertLessEqual(set(ios["smoke"]), tests)
        self.assertEqual(affected.check_ios(affected.load_map()), [])


if __name__ == "__main__":
    unittest.main()
