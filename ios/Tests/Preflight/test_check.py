import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import check


class PreflightTests(unittest.TestCase):
    def test_translation_can_reorder_format_arguments(self):
        self.assertEqual(check.arguments("%@ took %lld seconds"), check.arguments("%2$lld сек. за %1$@"))
        self.assertNotEqual(check.arguments("%lld"), check.arguments("%@"))
        self.assertEqual(check.arguments("Load %@%%"), {1: "@"})

    def test_duplicate_translation_reports_its_line(self):
        with tempfile.TemporaryDirectory() as root:
            file = Path(root) / "Example.strings"
            file.write_text('/* Example */\n"key" = "One";\n"key" = "Two";\n')
            with self.assertRaisesRegex(ValueError, "Example.strings:3: duplicate"):
                check.localization(file)

    def test_missing_literal_in_named_table_and_helper(self):
        with tempfile.TemporaryDirectory() as root:
            app = Path(root)
            (app / "Example.swift").write_text(
                'func exampleText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Example") }\n'
                'exampleText("existing.key")\n'
                'exampleText("missing.key")\n'
                'Text("another.key", tableName: "Example")\n'
            )
            errors = check.check_literal_localizations(app, {"Example": {"existing.key"}})
            self.assertEqual(len(errors), 2)
            self.assertIn("Example.swift:3: missing localization Example/missing.key", errors[0])
            self.assertIn("Example.swift:4: missing localization Example/another.key", errors[1])

    def test_new_authenticated_test_must_pass(self):
        with tempfile.TemporaryDirectory() as root, patch.object(check, "IOS", Path(root)):
            tests = Path(root) / "UITests"
            tests.mkdir()
            (tests / "ExampleUITests.swift").write_text(
                'final class ExampleUITests: XCTestCase {\n'
                '    func testFixture() throws {\n'
                '        let fixture = try AuthenticatedFixture(self)\n'
                '    }\n'
                '}\n'
            )
            results = {"testNodes": [{"name": "testFixture()", "result": "Skipped"}]}
            self.assertEqual(check.authenticated_tests(), {"testFixture"})
            self.assertEqual(check.check_authenticated_results(results), ["testFixture"])
            results["testNodes"][0]["result"] = "Passed"
            self.assertEqual(check.check_authenticated_results(results), [])

    def test_core_type_requires_import_in_each_swift_file(self):
        with tempfile.TemporaryDirectory() as root, patch.object(check, "IOS", Path(root)):
            core = Path(root) / "Sources" / "TalosCore"
            app = Path(root) / "Talos"
            core.mkdir(parents=True)
            app.mkdir()
            (core / "FieldMeasurement.swift").write_text("public struct FieldMeasurement {}\n")
            source = app / "Capture.swift"
            source.write_text('// FieldMeasurement\n#if TALOS_CAMERA\nlet value: FieldMeasurement? = nil\n#endif\n')
            self.assertIn("Capture.swift:3: add 'import TalosCore' for FieldMeasurement", check.check_core_imports()[0])
            source.write_text("import TalosCore\n" + source.read_text())
            self.assertEqual(check.check_core_imports(), [])


if __name__ == "__main__":
    unittest.main()
