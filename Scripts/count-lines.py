#!/usr/bin/env python3
"""Counts Zforge's lines of code, by area and by language.

    Scripts/count-lines.py              summary by area and by language
    Scripts/count-lines.py --files      ...and every counted file, largest first
    Scripts/count-lines.py --vendor     include the vendored 7-Zip source (Vendor/)
    Scripts/count-lines.py --json       machine-readable output

It counts the working tree: the files git tracks plus untracked files that are
not ignored, so uncommitted work is included. Only source code is counted
(Swift, C, C++, Objective-C, Python, shell, makefiles, assembly); documentation,
string catalogs, JSON, project files, snapshots and fixtures are not.

Each line is one of:
  code      it has code, even if a comment follows it;
  comment   it has only comments (Python docstrings count as comments);
  blank     it has only whitespace.

Comments are found by a lexer per language, so `//` inside a string is code,
Swift block comments nest and Swift raw, multi-line and interpolated strings
are understood.
"""
from __future__ import annotations

import argparse
import io
import json
import subprocess
import sys
import tokenize
from dataclasses import dataclass, field
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

# Language name and the scanner that classifies its lines.
EXTENSIONS = {
    ".swift": ("Swift", "swift"),
    ".c": ("C", "c"),
    ".h": ("C/C++ header", "c"),
    ".m": ("Objective-C", "c"),
    ".mm": ("Objective-C++", "c"),
    ".cpp": ("C++", "c"),
    ".cc": ("C++", "c"),
    ".cxx": ("C++", "c"),
    ".hpp": ("C++", "c"),
    ".py": ("Python", "python"),
    ".sh": ("Shell", "hash"),
    ".bash": ("Shell", "hash"),
    ".zsh": ("Shell", "hash"),
    ".mk": ("Makefile", "hash"),
    ".mak": ("Makefile", "hash"),
    ".asm": ("Assembly", "semicolon"),
    ".S": ("Assembly", "c"),
}
SHEBANGS = {"python": ("Python", "python"), "bash": ("Shell", "hash"), "zsh": ("Shell", "hash"),
            "sh": ("Shell", "hash")}

# Path prefix, area, group. The first matching prefix wins.
AREAS = [
    ("Zforge/", "App", "Product"),
    ("Shared/", "Shared", "Product"),
    ("ZforgeFinderExtension/", "Finder extension", "Product"),
    ("ZforgeTests/", "Unit tests", "Tests"),
    ("ZforgeUITests/", "UI tests", "Tests"),
    ("Scripts/tests/", "Script tests", "Tests"),
    ("Scripts/", "Scripts", "Tooling"),
    ("BuildSupport/", "Build support", "Tooling"),
    (".githooks/", "Git hooks", "Tooling"),
    ("Documentation/", "Documentation tools", "Tooling"),
    ("Vendor/", "7-Zip (vendored)", "Vendor"),
]
OTHER_AREA = ("Other", "Tooling")
GROUPS = ["Product", "Tests", "Tooling", "Vendor"]
VENDOR = "Vendor/"


@dataclass
class Counts:
    files: int = 0
    code: int = 0
    comment: int = 0
    blank: int = 0

    @property
    def total(self) -> int:
        return self.code + self.comment + self.blank

    def add(self, other: Counts) -> None:
        self.files += other.files
        self.code += other.code
        self.comment += other.comment
        self.blank += other.blank

    def as_dict(self) -> dict:
        return {"files": self.files, "code": self.code, "comment": self.comment, "blank": self.blank,
                "total": self.total}


@dataclass
class FileCount:
    path: str
    language: str
    area: str
    group: str
    counts: Counts


@dataclass
class Report:
    files: list = field(default_factory=list)

    def by(self, key) -> dict:
        totals: dict = {}
        for file in self.files:
            totals.setdefault(key(file), Counts()).add(file.counts)
        return totals

    def total(self) -> Counts:
        counts = Counts()
        for file in self.files:
            counts.add(file.counts)
        return counts


# Language detection

def language_of(path: str, text: str | None = None) -> tuple[str, str] | None:
    """Returns (language, scanner) for a path, or None when the file is not source code."""
    name = path.rsplit("/", 1)[-1]
    lowered = name.lower()
    if lowered.startswith(("makefile", "gnumakefile")):
        return ("Makefile", "hash")
    suffix = name[name.rfind("."):] if "." in name.lstrip(".") else ""
    if suffix:
        return EXTENSIONS.get(suffix) or EXTENSIONS.get(suffix.lower())
    if text is not None and text.startswith("#!"):
        interpreter = text.split("\n", 1)[0].split("/")[-1].split()
        if interpreter and interpreter[0] == "env" and len(interpreter) > 1:
            interpreter = interpreter[1:]
        if interpreter:
            program = interpreter[0].rstrip("0123456789.")
            return SHEBANGS.get(program)
    return None


def area_of(path: str) -> tuple[str, str]:
    for prefix, area, group in AREAS:
        if path.startswith(prefix):
            return area, group
    return OTHER_AREA


# Line classification

def classify(lines: list[str], code: set, comment: set) -> Counts:
    """Turns the 0-based line numbers that hold code or comments into counts."""
    counts = Counts(files=1)
    for number, line in enumerate(lines):
        if not line.strip():
            counts.blank += 1
        elif number in code or number not in comment:
            counts.code += 1
        else:
            counts.comment += 1
    return counts


class _CFamilyScanner:
    """Finds the lines with code and with comments in C-family source.

    Swift adds nested block comments, multi-line strings (\"\"\"), raw strings (#"..."#)
    and interpolation (\\( ... ), which may hold strings of its own); C-family languages
    add character literals.
    """

    def __init__(self, text: str, swift: bool):
        self.text = text
        self.swift = swift
        self.i = 0
        self.line = 0
        self.code: set = set()
        self.comment: set = set()

    def scan(self) -> None:
        self.code_until(interpolation=False)

    def advance(self, count: int = 1) -> None:
        for _ in range(count):
            if self.i >= len(self.text):
                return
            if self.text[self.i] == "\n":
                self.line += 1
            self.i += 1

    def mark(self, lines: set) -> None:
        if self.i < len(self.text) and not self.text[self.i].isspace():
            lines.add(self.line)

    def raw_hashes(self) -> int | None:
        """Number of '#' opening a Swift raw string at the cursor, or None."""
        end = self.i
        while end < len(self.text) and self.text[end] == "#":
            end += 1
        if end < len(self.text) and self.text[end] == '"':
            return end - self.i
        return None

    def code_until(self, interpolation: bool) -> None:
        """Scans code; inside an interpolation, stops after its closing parenthesis."""
        text = self.text
        depth = 0
        while self.i < len(text):
            char = text[self.i]
            if text.startswith("//", self.i):
                self.line_comment()
            elif text.startswith("/*", self.i):
                self.block_comment()
            elif char == '"' or (self.swift and char == "#" and self.raw_hashes() is not None):
                self.string()
            elif char == "'" and not self.swift:
                self.char_literal()
            else:
                if interpolation and char == "(":
                    depth += 1
                elif interpolation and char == ")":
                    if depth == 0:
                        self.mark(self.code)
                        self.advance()
                        return
                    depth -= 1
                self.mark(self.code)
                self.advance()

    def line_comment(self) -> None:
        while self.i < len(self.text) and self.text[self.i] != "\n":
            self.mark(self.comment)
            self.advance()

    def block_comment(self) -> None:
        text = self.text
        self.mark(self.comment)
        self.advance(2)
        depth = 1
        while self.i < len(text):
            if self.swift and text.startswith("/*", self.i):
                depth += 1
                self.mark(self.comment)
                self.advance(2)
            elif text.startswith("*/", self.i):
                depth -= 1
                self.mark(self.comment)
                self.advance(2)
                if depth == 0:
                    return
            else:
                self.mark(self.comment)
                self.advance()

    def string(self) -> None:
        text = self.text
        hashes = self.raw_hashes() or 0
        self.mark(self.code)
        self.advance(hashes)
        multiline = self.swift and text.startswith('"""', self.i)
        self.advance(3 if multiline else 1)
        close = ('"""' if multiline else '"') + "#" * hashes
        escape = "\\" + "#" * hashes
        while self.i < len(text):
            if text.startswith(close, self.i):
                self.mark(self.code)
                self.advance(len(close))
                return
            if text.startswith(escape, self.i):
                self.mark(self.code)
                self.advance(len(escape))
                if self.swift and self.i < len(text) and text[self.i] == "(":
                    self.mark(self.code)
                    self.advance()
                    self.code_until(interpolation=True)
                else:
                    self.mark(self.code)
                    self.advance()
                continue
            if text[self.i] == "\n" and not multiline:
                return  # Unterminated: recover at the end of the line.
            self.mark(self.code)
            self.advance()

    def char_literal(self) -> None:
        text = self.text
        self.mark(self.code)
        self.advance()
        while self.i < len(text) and text[self.i] != "\n":
            if text[self.i] == "\\":
                self.advance(2)
                continue
            if text[self.i] == "'":
                self.advance()
                return
            self.mark(self.code)
            self.advance()


def scan_c_family(text: str, swift: bool) -> tuple[set, set]:
    scanner = _CFamilyScanner(text, swift)
    scanner.scan()
    return scanner.code, scanner.comment


def scan_python(text: str) -> tuple[set, set]:
    code: set = set()
    comment: set = set()
    try:
        tokens = list(tokenize.generate_tokens(io.StringIO(text).readline))
    except (tokenize.TokenError, IndentationError, SyntaxError):
        return scan_prefixed(text, "#")
    layout = {tokenize.NL, tokenize.NEWLINE, tokenize.INDENT, tokenize.DEDENT, tokenize.ENDMARKER}
    previous = tokenize.NEWLINE
    for index, token in enumerate(tokens):
        rows = range(token.start[0] - 1, token.end[0])
        if token.type == tokenize.COMMENT:
            comment.add(token.start[0] - 1)
        elif token.type in layout:
            pass
        elif token.type == tokenize.STRING and previous in (tokenize.NEWLINE, tokenize.INDENT, tokenize.DEDENT) \
                and _ends_statement(tokens, index + 1):
            comment.update(rows)  # A docstring or another string on its own.
        else:
            code.update(rows)
        if token.type not in (tokenize.NL, tokenize.COMMENT):
            previous = token.type
    return code, comment


def _ends_statement(tokens: list, index: int) -> bool:
    for token in tokens[index:]:
        if token.type == tokenize.COMMENT:
            continue
        return token.type in (tokenize.NEWLINE, tokenize.ENDMARKER)
    return True


def scan_prefixed(text: str, marker: str) -> tuple[set, set]:
    """Lines starting with the marker are comments (a shebang too); every other line is code."""
    code: set = set()
    comment: set = set()
    for number, line in enumerate(text.split("\n")):
        stripped = line.strip()
        if stripped.startswith(marker):
            comment.add(number)
        elif stripped:
            code.add(number)
    return code, comment


def count_text(text: str, scanner: str) -> Counts:
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    if scanner in ("swift", "c"):
        code, comment = scan_c_family(text, swift=scanner == "swift")
    elif scanner == "python":
        code, comment = scan_python(text)
    elif scanner == "hash":
        code, comment = scan_prefixed(text, "#")
    elif scanner == "semicolon":
        code, comment = scan_prefixed(text, ";")
    else:
        raise ValueError(f"unknown scanner {scanner}")
    return classify(lines, code, comment)


# Collection

def candidate_paths(root: Path) -> list[str]:
    """Tracked files plus untracked files that are not ignored, relative to the root."""
    output = subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                            check=True, capture_output=True).stdout
    return sorted({path for path in output.decode("utf-8", "surrogateescape").split("\0") if path})


def collect(root: Path = REPO, include_vendor: bool = False) -> Report:
    report = Report()
    for path in candidate_paths(root):
        if path.startswith(VENDOR) and not include_vendor:
            continue
        file = root / path
        if file.is_symlink() or not file.is_file():
            continue  # Deleted from the working tree, a submodule or a link to another file.
        language = language_of(path)
        if language is None and "." in path.rsplit("/", 1)[-1].lstrip("."):
            continue  # Known not to be source; skip reading it.
        data = file.read_bytes()
        if b"\0" in data:
            continue
        text = data.decode("utf-8", "replace")
        language = language or language_of(path, text)
        if language is None:
            continue
        area, group = area_of(path)
        report.files.append(FileCount(path, language[0], area, group, count_text(text, language[1])))
    return report


# Output

HEADER = ("Files", "Code", "Comments", "Blank", "Total")


def row(label: str, counts: Counts, width: int) -> str:
    values = (counts.files, counts.code, counts.comment, counts.blank, counts.total)
    return f"{label:<{width}}" + "".join(f"{value:>11,}" for value in values)


def header(title: str, width: int) -> str:
    return f"{title:<{width}}" + "".join(f"{name:>11}" for name in HEADER)


def render(report: Report, include_vendor: bool, list_files: bool) -> str:
    total = report.total()
    by_area = report.by(lambda file: (file.group, file.area))
    by_language = report.by(lambda file: file.language)
    width = max([24] + [len(file.path) + 2 for file in report.files] if list_files else [24])
    rule = "-" * (width + 11 * len(HEADER))
    scope = "including Vendor/" if include_vendor else "without Vendor/ (--vendor includes it)"
    lines = [f"Zforge lines of code: tracked and untracked files, {scope}", ""]

    lines += [header("By area", width), rule]
    for group in GROUPS:
        areas = {area: counts for (area_group, area), counts in by_area.items() if area_group == group}
        if not areas:
            continue
        subtotal = Counts()
        for counts in areas.values():
            subtotal.add(counts)
        lines.append(row(group, subtotal, width))
        order = [area for _, area, area_group in AREAS if area_group == group] + [OTHER_AREA[0]]
        for area in sorted(areas, key=order.index):
            lines.append(row(f"  {area}", areas[area], width))
    lines += [rule, row("Total", total, width), ""]

    lines += [header("By language", width), rule]
    for language, counts in sorted(by_language.items(), key=lambda item: (-item[1].code, item[0])):
        lines.append(row(language, counts, width))
    lines += [rule, row("Total", total, width)]

    if list_files:
        lines += ["", header("By file", width), rule]
        for file in sorted(report.files, key=lambda file: (-file.counts.code, file.path)):
            lines.append(row(file.path, file.counts, width))

    lines += ["", "Code: lines with code. Comments: lines with only comments or docstrings. "
                  "Blank: whitespace only."]
    return "\n".join(lines)


def as_json(report: Report, include_vendor: bool, list_files: bool) -> str:
    by_area = report.by(lambda file: (file.group, file.area))
    groups = {}
    for (group, area), counts in by_area.items():
        groups.setdefault(group, {"total": Counts(), "areas": {}})
        groups[group]["total"].add(counts)
        groups[group]["areas"][area] = counts.as_dict()
    result = {
        "vendor": include_vendor,
        "total": report.total().as_dict(),
        "groups": {group: {"total": value["total"].as_dict(), "areas": value["areas"]}
                   for group, value in groups.items()},
        "languages": {language: counts.as_dict() for language, counts in report.by(lambda f: f.language).items()},
    }
    if list_files:
        result["files"] = [{"path": f.path, "language": f.language, "area": f.area, **f.counts.as_dict()}
                           for f in sorted(report.files, key=lambda f: f.path)]
    return json.dumps(result, indent=2)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Count Zforge's lines of code by area and language.")
    parser.add_argument("--vendor", action="store_true", help="include the vendored 7-Zip source (Vendor/)")
    parser.add_argument("--files", action="store_true", help="also list every counted file")
    parser.add_argument("--json", action="store_true", help="print JSON instead of tables")
    parser.add_argument("--root", type=Path, default=REPO, help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    report = collect(args.root, include_vendor=args.vendor)
    output = as_json if args.json else render
    print(output(report, args.vendor, args.files))
    return 0


if __name__ == "__main__":
    sys.exit(main())
