#!/usr/bin/env python3
"""Selects and runs the tests a change can affect.

The unit plan (`TestPlans/Unit.xctestplan`) always runs in full: it is fast and
runs offscreen. Only the UI tests mapped to the changed paths in
`TestPlans/ui-impact.json` run. A changed source file that no rule maps selects
the UI smoke plan and is reported, so the map gets updated.

Selected UI tests run offscreen, in parallel lanes, through the sibling
zforge-xcuitest-sim tool (RNF-Q08): it runs the unchanged XCUITests on
throwaway copies of a build without taking over the screen. The tests listed
under `offscreen.realOnly` in the map leave the app process (Finder, drag and
drop through the window server, out-of-process open panels); they run as real
XCUITests afterwards and take over the screen. Without the tool, every UI test
runs real.

Two platforms (ZF-108). `Scripts/zforge_platforms.py` tells which platforms build each
changed path, from the iOS targets' membership in `project.pbxproj`. A change the iOS
targets build also runs the whole `ZforgeMobileTests` target and the iOS UI tests mapped
in the map's `ios` section, on its Simulator destinations (the screen stays free); a
change that only the iOS targets build skips the macOS plans. The tool is looked up next to this checkout, then next to the main
checkout (so linked worktrees, such as ~/.t3/worktrees/..., find it), unless
ZFORGE_XCUISIM names it. Offscreen runs do not use macOS Automation Mode: the
tool answers XCTest's UI-automation requests from inside the app
(--automation-mode goes back to testmanagerd). Each checkout builds into its own
directory in the tool's work directory. Before a run, the builds of checkouts that no longer exist
are disposed of through the tool and results older than seven days are deleted.

Usage:
  Scripts/affected-tests.py                 # list the selection for uncommitted changes
  Scripts/affected-tests.py --base main     # ...for changes since a ref (plus uncommitted)
  Scripts/affected-tests.py --files A B     # ...for explicit paths
  Scripts/affected-tests.py --run           # run the unit plan, then the selected UI tests
  Scripts/affected-tests.py --run --no-ui   # run only the unit plan
  Scripts/affected-tests.py --run --ui-mode real   # run every selected UI test real
  Scripts/affected-tests.py --run --lanes 2        # offscreen lanes (default 3)
  Scripts/affected-tests.py --run --automation-mode  # offscreen through testmanagerd (Automation Mode on)
  Scripts/affected-tests.py --check         # validate the map against the sources and UI tests
  Scripts/affected-tests.py --run --platform ios   # only the iOS tests (macos, ios, all; default: auto)
  Scripts/affected-tests.py --run --ios-destination 'platform=iOS Simulator,name=iPhone Air,OS=latest'
"""

import argparse
import fnmatch
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import zforge_platforms as platforms  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
MAP = ROOT / "TestPlans" / "ui-impact.json"
SMOKE_PLAN = ROOT / "TestPlans" / "UI-Smoke.xctestplan"
UI_DIR = ROOT / "ZforgeUITests"
IOS_UI_DIR = ROOT / "ZforgeMobileUITests"
IOS_SOURCE_DIRS = ["ZforgeMobile"]
SOURCE_DIRS = ["Zforge", "Shared", "ZforgeFinderExtension", "TestCleanup"]
XCUISIM_NAME = "zforge-xcuitest-sim"
XCUISIM_WORK = Path(os.environ.get("XCUISIM_WORK", Path.home() / "Library/Caches/dev.xcuitestsim"))
XCUISIM_BUILT = ["libXCUISimAgent.dylib", "libXCUISimRunnerShim.dylib", "ScreenGuard"]
DEFAULT_DURATION = 30
RESULTS_RETENTION_DAYS = 7
BUILD_PREFIX = "zforge-affected-"


def load_map():
    return json.loads(MAP.read_text())


def matches(path, patterns):
    return any(fnmatch.fnmatchcase(path, pattern) for pattern in patterns)


def ui_tests(directory=None):
    """Every UI test of a UI test folder (default: the macOS one) as `Target/Class/testMethod`."""
    directory = directory or UI_DIR
    found = {}
    for file in sorted(directory.glob("*.swift")):
        current = None
        for line in file.read_text().splitlines():
            declared = re.match(r"\s*(?:final\s+)?class\s+(\w+)\s*:\s*XCTestCase", line)
            if declared:
                current = declared.group(1)
            method = re.match(r"\s*func\s+(test\w*)\s*\(", line)
            if method and current:
                found[f"{directory.name}/{current}/{method.group(1)}"] = file.relative_to(ROOT).as_posix()
    return found


def smoke_tests():
    plan = json.loads(SMOKE_PLAN.read_text())
    selected = plan["testTargets"][0].get("selectedTests", [])
    return [f"ZforgeUITests/{name.replace('()', '')}" for name in selected]


def changed_files(base):
    def git(*args):
        return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True).stdout.split("\n")
    files = set(git("diff", "--name-only", "HEAD"))
    files |= set(git("ls-files", "--others", "--exclude-standard"))
    if base:
        files |= set(git("diff", "--name-only", f"{base}...HEAD"))
    return sorted(f for f in files if f)


def select(files, members=None):
    """The macOS UI tests for the changed paths, and the paths no rule maps."""
    impact = load_map()
    tests = ui_tests()
    members = platforms.load_ios_members(ROOT) if members is None else members
    selected, unmapped = set(), []
    for path in files:
        if matches(path, impact["ignore"]) or platforms.platforms(path, members, ROOT) == {platforms.IOS}:
            continue
        if path.startswith("ZforgeUITests/"):
            # A changed UI test file reruns the tests it declares.
            selected |= {test for test, file in tests.items() if file == path}
            continue
        if path.startswith("ZforgeTests/") or path.startswith("ZforgeSnapshots/"):
            continue  # Covered by the full unit plan.
        rules = [rule for rule in impact["rules"] if matches(path, rule["paths"])]
        if not rules:
            unmapped.append(path)
        for rule in rules:
            selected |= set(rule["tests"])
    if unmapped:
        selected |= set(smoke_tests())
    return sorted(selected), unmapped


def select_ios(files, members=None):
    """The iOS UI tests for the changed paths the iOS targets build, and the paths no rule maps."""
    ios = load_map()["ios"]
    tests = ui_tests(IOS_UI_DIR)
    members = platforms.load_ios_members(ROOT) if members is None else members
    selected, unmapped = set(), []
    for path in files:
        if platforms.IOS not in platforms.platforms(path, members, ROOT) or matches(path, ios["ignore"]):
            continue
        if path.startswith(IOS_UI_DIR.name + "/"):
            selected |= {test for test, file in tests.items() if file == path}
            continue
        if path.startswith("ZforgeTests/"):
            continue  # Covered by the whole ZforgeMobileTests target.
        rules = [rule for rule in ios["rules"] if matches(path, rule["paths"])]
        if not rules:
            unmapped.append(path)
        for rule in rules:
            selected |= set(rule["tests"])
    if unmapped:
        selected |= set(ios["smoke"])
    return sorted(selected), unmapped


def unit_platforms(files, members=None, requested="auto"):
    """Which unit test runs a change needs: the macOS `Unit` plan unless the change only touches
    iOS (documentation-only changes keep running it), the iOS tests when iOS builds a path."""
    if requested != "auto":
        return {platforms.MACOS, platforms.IOS} if requested == "all" else {requested}
    members = platforms.load_ios_members(ROOT) if members is None else members
    found = platforms.affected_platforms(files, members, ROOT)
    return found or {platforms.MACOS}


def ios_command(destinations, ui_tests_selected):
    """xcodebuild for the whole iOS unit test target and the selected iOS UI tests."""
    command = ["xcodebuild", "test", "-project", "Zforge.xcodeproj", "-scheme", "ZforgeMobile"]
    for destination in destinations:
        command += ["-destination", destination]
    command += ["-only-testing:ZforgeMobileTests"]
    command += [f"-only-testing:{test}" for test in ui_tests_selected]
    return command


def partition(selected, impact):
    """Splits the selected UI tests into (offscreen, real) keeping the selection order."""
    real_only = impact.get("offscreen", {}).get("realOnly", {})
    return [t for t in selected if t not in real_only], [t for t in selected if t in real_only]


def plan_lanes(tests, lanes, durations):
    """Balances tests over at most `lanes` lanes, longest first, deterministically."""
    count = max(1, min(lanes, len(tests)))
    plan, load = [[] for _ in range(count)], [0.0] * count
    for test in sorted(tests, key=lambda t: (-durations.get(t, DEFAULT_DURATION), t)):
        index = load.index(min(load))
        plan[index].append(test)
        load[index] += durations.get(test, DEFAULT_DURATION)
    return [lane for lane in plan if lane]


def lane_outcomes(summary, plan):
    """Maps every planned test to 'passed', 'failed' or 'not run' from a run-lanes.py summary."""
    outcomes = {test: "not run" for lane in plan for test in lane}
    for result in summary.get("results", []):
        lane = plan[result["lane"] - 1]
        by_method = {test.rsplit("/", 1)[1]: test for test in lane}
        for method, status, _seconds in result.get("cases", []):
            if method in by_method:
                outcomes[by_method[method]] = status
    return outcomes


def xcuisim_candidates(root):
    """Where the offscreen tool may be: next to this checkout, then next to the main checkout.

    A linked worktree (for example one under ~/.t3/worktrees) has no sibling tool of its own;
    the tool sits next to the main checkout, the parent of the shared git directory.
    """
    candidates = [root.parent / XCUISIM_NAME]
    common = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
                            cwd=root, capture_output=True, text=True)
    if common.returncode == 0 and common.stdout.strip():
        main = Path(common.stdout.strip()).resolve().parent
        if main.parent / XCUISIM_NAME not in candidates:
            candidates.append(main.parent / XCUISIM_NAME)
    return candidates


def locate_xcuisim(root, environment):
    """The offscreen tool: `ZFORGE_XCUISIM` when set, else the first candidate that holds it."""
    if environment.get("ZFORGE_XCUISIM"):
        return Path(environment["ZFORGE_XCUISIM"])
    candidates = xcuisim_candidates(root)
    return next((c for c in candidates if (c / "Scripts" / "run-lanes.py").is_file()), candidates[0])


def xcuisim_missing(location, searched=()):
    """Why the offscreen tool cannot run, or None."""
    for script in ("Scripts/run-lanes.py", "Scripts/build-for-testing.sh"):
        if not (location / script).is_file():
            places = ", ".join(str(p) for p in searched) or str(location)
            return f"zforge-xcuitest-sim not found at {places} (set ZFORGE_XCUISIM)"
    for product in XCUISIM_BUILT:
        if not (XCUISIM_WORK / "build" / product).exists():
            return f"{product} is not built; run {location}/Scripts/build-tools.sh"
    return None


def offscreen_build_dir(root, work=None):
    """Each checkout builds into its own directory: concurrent worktrees would otherwise build over each
    other and test each other's code."""
    return Path(work or XCUISIM_WORK) / "builds" / (BUILD_PREFIX + checkout_build_name(root))


def checkout_build_name(root):
    """The part of a checkout's offscreen build directory name after `BUILD_PREFIX`."""
    # T3 worktrees end in the repository's own name (…/worktrees/Zforge/<branch>/Zforge), like
    # the main checkout, so the name alone is not enough: a digest of the full path tells them apart.
    # The digest ignores case, as macOS volumes do: git may list a path in another case than the
    # one the script was started from.
    digest = hashlib.sha256(str(Path(root).resolve()).casefold().encode()).hexdigest()[:8]
    return f"{Path(root).name}-{digest}"


def lane_command(xcuisim, name, results, products, plan, automation_mode=False):
    """run-lanes.py for the planned lanes. Without Automation Mode (the default), the tool answers
    XCTest's UI-automation requests itself, so macOS never shows "Automation Running" or asks to
    authenticate; `automation_mode` goes back to testmanagerd's accessibility path."""
    command = [sys.executable, str(xcuisim / "Scripts" / "run-lanes.py"), "--name", name, "--results", str(results),
               "--watch", "Zforge", "--watch", "ZforgeUITests-Runner",
               "--products", str(products), "--app-group-suffix",
               "--plist-suffix-key", "ZforgeAppGroupIdentifier"]
    if not automation_mode:
        command += ["--env", "XCUISIM_NO_AUTOMATION_MODE=1"]
    for lane in plan:
        command += ["--lane", ",".join(lane)]
    return command


def offscreen_build_command(xcuisim, derived):
    """The offscreen build is not instrumented for code coverage: the tool drops the coverage entries
    from its xctestruns, and every lane app would otherwise leave an LLVM profile in its sandbox
    container, which macOS keeps this script out of (ZF-115)."""
    return [str(xcuisim / "Scripts" / "build-for-testing.sh"), str(derived), "-project", "Zforge.xcodeproj",
            "-scheme", "Zforge", "-testPlan", "UI-Full", "-configuration", "Debug",
            "-destination", "platform=macOS,arch=arm64", "-enableCodeCoverage", "NO"]


def live_checkout_names(root):
    """The build names (`checkout_build_name`) of every checkout of this repository (the main one and
    its linked worktrees), which name their offscreen builds."""
    output = subprocess.run(["git", "worktree", "list", "--porcelain"], cwd=root, check=True,
                            capture_output=True, text=True).stdout
    return {checkout_build_name(Path(line[len("worktree "):]))
            for line in output.splitlines() if line.startswith("worktree ")}


def stale_builds(builds, live):
    """Offscreen builds whose checkout no longer exists (ZF-118). Builds named otherwise are not this
    script's and are left alone."""
    if not builds.is_dir():
        return []
    live = {name.casefold() for name in live}
    return sorted(d for d in builds.iterdir()
                  if d.is_dir() and d.name.startswith(BUILD_PREFIX) and d.name[len(BUILD_PREFIX):].casefold() not in live)


RUN_DATE = re.compile(r"^affected-(\d{8})-\d{6}")


def expired_results(results, now, days=RESULTS_RETENTION_DAYS):
    """Offscreen results older than `days` (ZF-118), dated by the run name this script gives them
    (`affected-YYYYMMDD-HHMMSS`), or by modification time for entries named otherwise."""
    if not results.is_dir():
        return []
    cutoff = now - days * 86_400
    expired = []
    for entry in results.iterdir():
        match = RUN_DATE.match(entry.name)
        when = (time.mktime(time.strptime(match.group(1), "%Y%m%d")) + 86_400 if match
                else entry.lstat().st_mtime)
        if when < cutoff:
            expired.append(entry)
    return sorted(expired)


def prune_work_directory(xcuisim, root=ROOT, work=None, now=None):
    """Before a run: disposes of the offscreen builds of checkouts that no longer exist (through the
    tool, which unregisters them and refuses while one of their processes is alive) and deletes
    results older than the retention. Returns (builds disposed, results deleted)."""
    work = Path(work or XCUISIM_WORK)
    stale = stale_builds(work / "builds", live_checkout_names(root))
    disposed = []
    for build in stale if xcuisim else []:
        # One at a time: the tool stops at the first failure (Finder writing a .DS_Store into a folder
        # being deleted), and one build must not keep the others.
        command = [sys.executable, str(xcuisim / "Scripts" / "copy_hygiene.py"), "dispose", str(build)]
        report = subprocess.run(command, capture_output=True, text=True)
        if build.exists():
            output = (report.stdout + report.stderr).strip().splitlines()
            print(f"warning: kept the offscreen build of a removed checkout, {build.name}: "
                  + (output[-1] if output else f"exit {report.returncode}"))
        else:
            disposed.append(build)
    expired = expired_results(work / "affected-results", now if now is not None else time.time())
    for entry in expired:
        if entry.is_dir() and not entry.is_symlink():
            shutil.rmtree(entry, ignore_errors=True)
        else:
            entry.unlink(missing_ok=True)
    return disposed, expired


def run_offscreen(xcuisim, tests, lanes, durations, automation_mode=False):
    """Builds into the tool's work directory and runs the tests in offscreen lanes. Returns failures."""
    derived = offscreen_build_dir(ROOT)
    build = offscreen_build_command(xcuisim, derived)
    print("$ " + " ".join(build), flush=True)
    if subprocess.run(build, cwd=ROOT).returncode != 0:
        return list(tests)
    plan = plan_lanes(tests, lanes, durations)
    name = time.strftime("affected-%Y%m%d-%H%M%S")
    results = XCUISIM_WORK / "affected-results"
    command = lane_command(xcuisim, name, results, derived / "Build" / "Products", plan, automation_mode)
    print(f"Running {len(tests)} UI tests offscreen in {len(plan)} lanes (the screen stays free).", flush=True)
    status = subprocess.run(command, cwd=ROOT, stdout=subprocess.DEVNULL).returncode
    summary_path = results / f"{name}.json"
    if not summary_path.is_file():
        print(f"error: offscreen run left no summary (exit {status})")
        return list(tests)
    summary = json.loads(summary_path.read_text())
    outcomes = lane_outcomes(summary, plan)
    for test, outcome in outcomes.items():
        print(f"  {outcome:8} {test}")
    for problem in ("error", "interrupted"):
        if problem in summary:
            print(f"error: offscreen run {problem}: {summary[problem]}")
    if summary.get("aborted_for_system_dialog"):
        print("error: a system dialog came to the front; the offscreen run was aborted")
    print(f"Offscreen results: {results}/{name}*  (screen guard: {summary.get('guard', 'n/a')})")
    return [test for test, outcome in outcomes.items() if outcome != "passed"]


def check():
    impact = load_map()
    tests = ui_tests()
    problems = []
    offscreen = impact.get("offscreen", {})
    for test in offscreen.get("realOnly", {}):
        if test not in tests:
            problems.append(f"offscreen.realOnly names a missing UI test: {test}")
    for test in offscreen.get("durations", {}):
        if test not in tests:
            problems.append(f"offscreen.durations names a missing UI test: {test}")
    referenced = set(smoke_tests())
    for rule in impact["rules"]:
        referenced |= set(rule["tests"])
        for test in rule["tests"]:
            if test not in tests:
                problems.append(f"Rule '{rule['name']}' names a missing UI test: {test}")
        for pattern in rule["paths"]:
            if not any(fnmatch.fnmatchcase(p.relative_to(ROOT).as_posix(), pattern) for p in ROOT.rglob("*") if p.is_file()):
                problems.append(f"Rule '{rule['name']}' path matches no file: {pattern}")
    for test in smoke_tests():
        if test not in tests:
            problems.append(f"UI-Smoke names a missing UI test: {test}")
    for test in sorted(set(tests) - referenced):
        problems.append(f"UI test reached by no rule: {test}")
    for directory in SOURCE_DIRS:
        for file in sorted((ROOT / directory).rglob("*")):
            if not file.is_file():
                continue
            path = file.relative_to(ROOT).as_posix()
            if not matches(path, impact["ignore"]) and not any(matches(path, r["paths"]) for r in impact["rules"]):
                problems.append(f"Source file mapped by no rule: {path}")
    problems += check_ios(impact)
    for problem in problems:
        print(problem)
    ios = impact.get("ios", {})
    print(f"{len(tests)} UI tests, {len(impact['rules'])} rules; iOS: {len(ui_tests(IOS_UI_DIR))} UI tests, "
          f"{len(ios.get('rules', []))} rules; {len(problems)} problems")
    return 1 if problems else 0


def ios_sources(members):
    """Every file the iOS targets build outside the test folders: `ZforgeMobile/` and the
    macOS app's files the iOS app compiles."""
    sources = set()
    for directory in IOS_SOURCE_DIRS:
        sources |= {f.relative_to(ROOT).as_posix() for f in (ROOT / directory).rglob("*") if f.is_file()}
    for member in members:
        if member.startswith("ZforgeTests/"):
            continue
        path = ROOT / member
        if path.is_dir():
            sources |= {f.relative_to(ROOT).as_posix() for f in path.rglob("*") if f.is_file()}
        elif path.is_file():
            sources.add(member)
    return sources


def check_ios(impact):
    ios = impact.get("ios")
    if not ios:
        return ["the map has no ios section"]
    problems = []
    for key in ("destinations", "ignore", "smoke", "rules"):
        if key not in ios:
            problems.append(f"the ios section has no {key}")
    if problems:
        return problems
    tests = ui_tests(IOS_UI_DIR)
    members = platforms.load_ios_members(ROOT)
    referenced = set(ios["smoke"])
    for test in ios["smoke"]:
        if test not in tests:
            problems.append(f"iOS smoke names a missing UI test: {test}")
    for rule in ios["rules"]:
        for test in rule["tests"]:
            referenced.add(test)
            if test not in tests:
                problems.append(f"iOS rule '{rule['name'][:40]}' names a missing UI test: {test}")
        for pattern in rule["paths"]:
            if not any(fnmatch.fnmatchcase(path, pattern) for path in ios_sources(members) | set(platforms.SHARED_INPUTS)
                       | {f"Zforge.xcodeproj/xcshareddata/xcschemes/{f.name}" for f in
                          (ROOT / "Zforge.xcodeproj/xcshareddata/xcschemes").glob("*.xcscheme")}):
                problems.append(f"iOS rule '{rule['name'][:40]}' path matches nothing the iOS targets build: {pattern}")
    for test in sorted(set(tests) - referenced):
        problems.append(f"iOS UI test reached by no rule: {test}")
    for path in sorted(ios_sources(members)):
        if not matches(path, ios["ignore"]) and not any(matches(path, r["paths"]) for r in ios["rules"]):
            problems.append(f"iOS source file mapped by no rule: {path}")
    return problems


def xcodebuild(plan, only=()):
    command = ["xcodebuild", "test", "-project", "Zforge.xcodeproj", "-scheme", "Zforge",
               "-destination", "platform=macOS", "-testPlan", plan]
    command += [f"-only-testing:{test}" for test in only]
    print("$ " + " ".join(command), flush=True)
    return subprocess.run(command, cwd=ROOT).returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--base", help="also include changes since this ref")
    parser.add_argument("--files", nargs="+", help="explicit changed paths, relative to the project root")
    parser.add_argument("--run", action="store_true", help="run the unit plan and the selected UI tests")
    parser.add_argument("--no-ui", action="store_true", help="with --run, skip the UI tests")
    parser.add_argument("--check", action="store_true", help="validate the impact map")
    parser.add_argument("--ui-mode", choices=["auto", "offscreen", "real"], default="auto",
                        help="auto: offscreen through zforge-xcuitest-sim when available, real otherwise")
    parser.add_argument("--lanes", type=int, default=3, help="offscreen lanes (default 3)")
    parser.add_argument("--automation-mode", action="store_true",
                        help="offscreen through testmanagerd's accessibility (turns macOS Automation Mode on)")
    parser.add_argument("--platform", choices=["auto", "macos", "ios", "all"], default="auto",
                        help="auto: the platforms whose builds read the changed paths")
    parser.add_argument("--ios-destination", action="append",
                        help="iOS Simulator destination (repeatable); default: the map's ios.destinations")
    args = parser.parse_args()
    if args.check:
        return check()
    files = args.files or changed_files(args.base)
    members = platforms.load_ios_members(ROOT)
    runs = unit_platforms(files, members, args.platform)
    selected, unmapped = select(files, members) if platforms.MACOS in runs else ([], [])
    ios_selected, ios_unmapped = select_ios(files, members) if platforms.IOS in runs else ([], [])
    impact = load_map()
    destinations = args.ios_destination or impact["ios"]["destinations"]
    print(f"Changed files: {len(files)}")
    for path in unmapped:
        print(f"warning: no UI impact rule maps {path}; selecting UI-Smoke. Update TestPlans/ui-impact.json.")
    for path in ios_unmapped:
        print(f"warning: no iOS UI impact rule maps {path}; selecting the iOS smoke tests. Update TestPlans/ui-impact.json.")
    if platforms.MACOS in runs:
        print("Unit plan: all tests")
        print(f"UI tests ({len(selected)}):" + ("" if selected else " none"))
        for test in selected:
            print(f"  {test}")
    else:
        print("macOS: not run (--platform)" if args.platform != "auto"
              else "macOS: not affected (only iOS builds the changed paths)")
    if platforms.IOS in runs:
        print(f"iOS: ZforgeMobileTests (all) on {'; '.join(destinations)}")
        print(f"iOS UI tests ({len(ios_selected)}):" + ("" if ios_selected else " none"))
        for test in ios_selected:
            print(f"  {test}")
    offscreen, real = partition(selected, impact)
    xcuisim = locate_xcuisim(ROOT, os.environ)
    searched = [] if os.environ.get("ZFORGE_XCUISIM") else xcuisim_candidates(ROOT)
    missing = xcuisim_missing(xcuisim, searched) if args.ui_mode != "real" else "real mode requested"
    if missing and args.ui_mode == "offscreen":
        print(f"error: {missing}")
        return 2
    if missing:
        if selected and args.ui_mode == "auto":
            print(f"note: {missing}; UI tests run real.")
        offscreen, real = [], selected
    if selected:
        print(f"Offscreen: {len(offscreen)}, real (takes over the screen): {len(real)}")
    if not args.run:
        return 0
    disposed, expired = prune_work_directory(None if missing else xcuisim)
    if disposed or expired:
        print(f"Work directory: disposed of {len(disposed)} offscreen builds of removed checkouts, "
              f"deleted {len(expired)} results older than {RESULTS_RETENTION_DAYS} days.")
    ios_status = 0
    if platforms.IOS in runs:
        command = ios_command(destinations, [] if args.no_ui else ios_selected)
        print("$ " + " ".join(command), flush=True)
        ios_status = subprocess.run(command, cwd=ROOT).returncode
    if platforms.MACOS not in runs:
        return ios_status
    status = xcodebuild("Unit")
    if status != 0 or args.no_ui or not selected:
        return status or ios_status
    failures = run_offscreen(xcuisim, offscreen, args.lanes, impact["offscreen"]["durations"],
                             args.automation_mode) if offscreen else []
    real_status = 0
    if real:
        print(f"Running {len(real)} UI tests real: they take over the screen until they finish.", flush=True)
        real_status = xcodebuild("UI-Full", real)
    if failures:
        print(f"Offscreen failures ({len(failures)}):")
        for test in failures:
            print(f"  {test}")
    return 1 if failures or real_status or ios_status else 0


if __name__ == "__main__":
    sys.exit(main())
