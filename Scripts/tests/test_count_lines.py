"""Tests for Scripts/count-lines.py: each line is classified as code, comment or blank per
language, files are found and attributed to areas and languages, and Vendor/ is counted only
on request.

Run: python3 -m unittest discover -s Scripts/tests -v
"""
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "count-lines.py"
spec = importlib.util.spec_from_file_location("count_lines", SCRIPT)
count_lines = importlib.util.module_from_spec(spec)
sys.modules["count_lines"] = count_lines  # dataclasses look the module up while it loads.
spec.loader.exec_module(count_lines)


def counts(text, scanner):
    result = count_lines.count_text(text, scanner)
    return result.code, result.comment, result.blank


class SwiftTests(unittest.TestCase):
    def test_comments_code_and_blank_lines(self):
        source = "// File header\n\nimport Foundation\nlet value = 1 // trailing note\n"
        self.assertEqual(counts(source, "swift"), (2, 1, 1))

    def test_block_comments_nest_and_blank_lines_inside_are_blank(self):
        source = "/* outer\n/* inner */\n\nstill outer */\nlet value = 1\n"
        self.assertEqual(counts(source, "swift"), (1, 3, 1))

    def test_comment_markers_inside_strings_are_code(self):
        source = 'let url = "https://example.com /* no comment */"\nlet next = 2\n'
        self.assertEqual(counts(source, "swift"), (2, 0, 0))

    def test_multiline_string_lines_are_code(self):
        source = 'let text = """\n// not a comment\n/* nor this\n"""\n// a comment\n'
        self.assertEqual(counts(source, "swift"), (4, 1, 0))

    def test_raw_string_ends_only_at_its_delimiter(self):
        source = 'let raw = #"a "quoted" // part"#\n// a comment\n'
        self.assertEqual(counts(source, "swift"), (1, 1, 0))

    def test_interpolation_may_hold_strings(self):
        source = 'let s = "\\(map["//"] ?? "x")" // note\n/* comment */\nlet t = 1\n'
        self.assertEqual(counts(source, "swift"), (2, 1, 0))

    def test_interpolation_inside_a_multiline_string(self):
        source = 'let s = """\n\\(value("\\"")) text\n"""\n// after\n'
        self.assertEqual(counts(source, "swift"), (3, 1, 0))

    def test_directives_starting_with_a_hash_are_code(self):
        source = "#if DEBUG\nlet flag = #selector(run) // note\n#endif\n"
        self.assertEqual(counts(source, "swift"), (3, 0, 0))


class CFamilyTests(unittest.TestCase):
    def test_block_comments_do_not_nest(self):
        source = "/* first /* second */ int value = 1;\n/* only a comment */\n"
        self.assertEqual(counts(source, "c"), (1, 1, 0))

    def test_a_quote_character_literal_does_not_open_a_string(self):
        source = "char quote = '\"'; // note\nchar slash = '/';\n// comment\n"
        self.assertEqual(counts(source, "c"), (2, 1, 0))

    def test_an_unterminated_string_ends_at_the_end_of_its_line(self):
        source = 'const char *s = "open\n// comment\n'
        self.assertEqual(counts(source, "c"), (1, 1, 0))

    def test_windows_line_endings(self):
        source = "int a;\r\n\r\n// comment\r\n"
        self.assertEqual(counts(source, "c"), (1, 1, 1))


class PythonTests(unittest.TestCase):
    def test_docstrings_are_comments_and_other_strings_are_code(self):
        source = ('"""Module docstring\nover two lines."""\nimport os\n\n'
                  'def run():\n    """Function docstring."""\n    text = """not a docstring"""\n'
                  '    return text  # trailing note\n# a comment\n')
        self.assertEqual(counts(source, "python"), (4, 4, 1))

    def test_a_string_used_in_an_expression_is_code(self):
        source = '"{}".format(1)\n"a" + "b"\n'
        self.assertEqual(counts(source, "python"), (2, 0, 0))

    def test_invalid_source_falls_back_to_hash_comments(self):
        source = "# comment\ndef broken(:\n    '''unterminated\n"
        self.assertEqual(counts(source, "python"), (2, 1, 0))


class PrefixedCommentTests(unittest.TestCase):
    def test_shell_and_makefiles(self):
        source = "#!/bin/sh\n# comment\n\necho hi # note\n"
        self.assertEqual(counts(source, "hash"), (1, 2, 1))

    def test_assembly(self):
        self.assertEqual(counts("; comment\nmov eax, 1 ; note\n", "semicolon"), (1, 1, 0))

    def test_an_unknown_scanner_is_rejected(self):
        with self.assertRaises(ValueError):
            count_lines.count_text("", "unknown")


class DetectionTests(unittest.TestCase):
    def test_languages_by_extension(self):
        self.assertEqual(count_lines.language_of("Zforge/App.swift"), ("Swift", "swift"))
        self.assertEqual(count_lines.language_of("Zforge/Native/Bridge.mm"), ("Objective-C++", "c"))
        self.assertEqual(count_lines.language_of("Vendor/7zip/C/Sort.C"), ("C", "c"))
        self.assertEqual(count_lines.language_of("Vendor/7zip/Asm/x86/Crc.S"), ("Assembly", "c"))
        self.assertEqual(count_lines.language_of("Vendor/7zip/Asm/x86/Crc.asm"), ("Assembly", "semicolon"))

    def test_makefiles_by_name(self):
        self.assertEqual(count_lines.language_of("Vendor/7zip/CPP/makefile.gcc"), ("Makefile", "hash"))
        self.assertEqual(count_lines.language_of("BuildSupport/Makefile"), ("Makefile", "hash"))

    def test_extensionless_files_by_shebang(self):
        self.assertEqual(count_lines.language_of(".githooks/pre-commit", "#!/bin/sh\nexit 0\n"), ("Shell", "hash"))
        self.assertEqual(count_lines.language_of("tool", "#!/usr/bin/env python3\n"), ("Python", "python"))
        self.assertIsNone(count_lines.language_of("LICENSE", "MIT License\n"))

    def test_non_source_files_are_not_counted(self):
        for path in ("README.md", "Zforge/Localizable.xcstrings", "TestPlans/ui-impact.json", ".gitignore",
                     "ZforgeSnapshots/View/light.png"):
            self.assertIsNone(count_lines.language_of(path), path)

    def test_areas(self):
        self.assertEqual(count_lines.area_of("Zforge/Views/A.swift"), ("App", "Product"))
        self.assertEqual(count_lines.area_of("Scripts/tests/test_a.py"), ("Script tests", "Tests"))
        self.assertEqual(count_lines.area_of("Scripts/a.py"), ("Scripts", "Tooling"))
        self.assertEqual(count_lines.area_of("Vendor/7zip/C/Sort.c"), ("7-Zip (vendored)", "Vendor"))
        self.assertEqual(count_lines.area_of("tool.py"), ("Other", "Tooling"))


class CollectionTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        files = {
            "Zforge/App.swift": "import SwiftUI\n// comment\n\nlet a = 1\n",
            "ZforgeTests/AppTests.swift": "import XCTest\n",
            "Scripts/tool.py": '"""Docstring."""\nprint(1)\n',
            ".githooks/pre-commit": "#!/bin/sh\nexec true\n",
            "Vendor/7zip/C/Sort.c": "int a;\n/* comment */\n",
            "README.md": "# Zforge\n",
            "Zforge/Removed.swift": "let gone = 1\n",
            "Zforge/Ignored.swift": "let ignored = 1\n",
            "Zforge/Binary.swift": "let\0binary\n",
            ".gitignore": "Ignored.swift\n",
        }
        for path, text in files.items():
            (self.root / path).parent.mkdir(parents=True, exist_ok=True)
            (self.root / path).write_text(text)
        subprocess.run(["git", "init", "-q"], cwd=self.root, check=True)
        subprocess.run(["git", "add", "Zforge/App.swift", "Zforge/Removed.swift", "Vendor", ".githooks", "README.md",
                        "Zforge/Binary.swift"], cwd=self.root, check=True)
        (self.root / "Zforge/Removed.swift").unlink()  # Tracked, deleted from the working tree.
        (self.root / "Zforge/Link.swift").symlink_to("App.swift")  # Untracked link: not counted twice.

    def paths(self, report):
        return sorted(file.path for file in report.files)

    def test_tracked_and_untracked_source_files_without_vendor(self):
        report = count_lines.collect(self.root)
        self.assertEqual(self.paths(report), [".githooks/pre-commit", "Scripts/tool.py", "Zforge/App.swift",
                                              "ZforgeTests/AppTests.swift"])
        total = report.total()
        self.assertEqual((total.files, total.code, total.comment, total.blank), (4, 5, 3, 1))

    def test_vendor_on_request(self):
        report = count_lines.collect(self.root, include_vendor=True)
        self.assertIn("Vendor/7zip/C/Sort.c", self.paths(report))
        vendor = report.by(lambda file: file.group)["Vendor"]
        self.assertEqual((vendor.files, vendor.code, vendor.comment), (1, 1, 1))

    def test_attribution_by_area_and_language(self):
        report = count_lines.collect(self.root)
        areas = report.by(lambda file: file.area)
        self.assertEqual(sorted(areas), ["App", "Git hooks", "Scripts", "Unit tests"])
        languages = report.by(lambda file: file.language)
        self.assertEqual(languages["Swift"].files, 2)
        self.assertEqual((languages["Python"].code, languages["Python"].comment), (1, 1))
        self.assertEqual(languages["Shell"].files, 1)

    def run_main(self, *args):
        output = StringIO()
        with redirect_stdout(output):
            self.assertEqual(count_lines.main(["--root", str(self.root), *args]), 0)
        return output.getvalue()

    def test_json_output(self):
        result = json.loads(self.run_main("--json", "--files"))
        self.assertFalse(result["vendor"])
        self.assertEqual(result["total"], {"files": 4, "code": 5, "comment": 3, "blank": 1, "total": 9})
        self.assertEqual(result["groups"]["Product"]["areas"]["App"]["code"], 2)
        self.assertEqual(result["groups"]["Tests"]["total"]["files"], 1)
        self.assertEqual([file["path"] for file in result["files"]],
                         [".githooks/pre-commit", "Scripts/tool.py", "Zforge/App.swift", "ZforgeTests/AppTests.swift"])

    def test_table_output(self):
        table = self.run_main("--vendor", "--files")
        self.assertIn("including Vendor/", table)
        lines = table.splitlines()
        product = lines.index(next(line for line in lines if line.startswith("Product")))
        self.assertTrue(lines[product + 1].startswith("  App "))
        self.assertEqual(lines[product].split()[1:], ["1", "2", "1", "1", "4"])
        totals = [line.split()[1:] for line in lines if line.startswith("Total")]
        self.assertEqual(totals, [["5", "6", "4", "1", "11"]] * 2)
        self.assertTrue(any(line.startswith("Vendor/7zip/C/Sort.c") for line in lines))


if __name__ == "__main__":
    unittest.main()
