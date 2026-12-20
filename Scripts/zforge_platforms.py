"""Which platforms a changed path of the project builds into (ZF-108).

The macOS app owns the synchronized folders `Zforge/`, `Shared/` and `ZforgeTests/`; the iOS
targets compile only the files their membership exceptions in `project.pbxproj` name (staging
step of ZF-97), plus their own folders `ZforgeMobile/` and `ZforgeMobileUITests/`. Used by
`Scripts/affected-tests.py` (which tests run) and `Scripts/check-warnings.py` (which builds the
warning gate runs).
"""

import re
from pathlib import Path

MACOS = "macos"
IOS = "ios"
PBXPROJ = "Zforge.xcodeproj/project.pbxproj"
IOS_TARGETS = ("ZforgeMobile", "ZforgeMobileTests", "ZforgeMobileUITests")
# Folders only the iOS targets build.
IOS_FOLDERS = ("ZforgeMobile/", "ZforgeMobileUITests/")
# Inputs of every build: the project and the 7-Zip build support.
SHARED_INPUTS = (PBXPROJ, "BuildSupport/")
SCHEMES = "Zforge.xcodeproj/xcshareddata/xcschemes/"
# Paths no build reads.
NOT_BUILT = ("Documentation/", "Scripts/", "TestPlans/", ".githooks/", "ZforgeSnapshots/")

EXCEPTION_SET = re.compile(
    r'/\* Exceptions for "(?P<folder>[^"]+)" folder in "(?P<target>[^"]+)" target \*/ = \{'
    r'(?P<body>.*?)\n\t\t\};', re.S)
LIST_ENTRY = re.compile(r'^\s*"?(?P<entry>[^",]+?)"?,\s*$', re.M)


def ios_members(pbxproj_text):
    """The paths, relative to the project root, that the iOS targets compile from the macOS
    app's synchronized folders: each a file or a folder (an asset catalog, an icon)."""
    members = set()
    for match in EXCEPTION_SET.finditer(pbxproj_text):
        folder, target = match.group("folder"), match.group("target")
        if target not in IOS_TARGETS or folder + "/" in IOS_FOLDERS:
            continue  # An iOS folder's own exceptions leave files out of it (Info.plist).
        listing = re.search(r"membershipExceptions = \((?P<list>.*?)\);", match.group("body"), re.S)
        if listing:
            members |= {f"{folder}/{m.group('entry').strip()}" for m in LIST_ENTRY.finditer(listing.group("list"))}
    return members


def load_ios_members(root):
    path = Path(root) / PBXPROJ
    return ios_members(path.read_text()) if path.is_file() else set()


def is_member(path, members):
    return any(path == member or path.startswith(member + "/") for member in members)


def is_ios_only_source(root, path):
    """A shared-folder file wrapped whole in `#if os(iOS)` (the iOS test suites) builds nothing
    on macOS."""
    file = Path(root) / path
    if file.suffix != ".swift" or not file.is_file():
        return False
    for line in file.read_text(errors="replace").splitlines():
        stripped = line.strip()
        if stripped and not stripped.startswith("//"):
            return stripped == "#if os(iOS)"
    return False


def platforms(path, members, root=None):
    """The platforms whose build reads `path`: a subset of {MACOS, IOS}; empty for paths no
    build reads (documentation, scripts, test plans, snapshot references)."""
    if path.endswith(".md") or path.startswith(NOT_BUILT):
        return set()
    if path.startswith(IOS_FOLDERS):
        return {IOS}
    if path.startswith(SCHEMES):
        return {IOS} if Path(path).stem.startswith("ZforgeMobile") else {MACOS}
    if path.startswith(SHARED_INPUTS):
        return {MACOS, IOS}
    if is_member(path, members):
        if root is not None and is_ios_only_source(root, path):
            return {IOS}
        return {MACOS, IOS}
    return {MACOS}


def affected_platforms(paths, members, root=None):
    found = set()
    for path in paths:
        found |= platforms(path, members, root)
    return found
