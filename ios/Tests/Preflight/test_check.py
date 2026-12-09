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
            path = "TalosUITests/ExampleUITests/testFixture"
            self.assertEqual(check.authenticated_tests(), {path})
            self.assertEqual(check.check_authenticated_results([(path, "Skipped")]), [path])
            self.assertEqual(
                check.check_authenticated_results([("TalosUITests/AnotherUITests/testFixture", "Passed")]),
                [path],
            )
            self.assertEqual(check.check_authenticated_results([(path, "Passed")]), [])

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

    def test_targeted_retry_requires_the_selected_method(self):
        selection = "TalosUITests/ExampleUITests/testFailedJourney"
        test = {"nodeType": "Test Case", "name": "testFailedJourney()", "result": "Passed"}
        suite = {"nodeType": "Test Suite", "name": "AnotherUITests", "children": [test]}
        bundle = {"nodeType": "UI test bundle", "name": "TalosUITests", "children": [suite]}
        nodes = [{"nodeType": "Test Plan", "children": [bundle]}]
        self.assertEqual(check.check_authenticated_results(check.test_cases(nodes), selection), [selection])
        suite["name"] = "ExampleUITests"
        self.assertEqual(check.check_authenticated_results(check.test_cases(nodes), selection), [])
        test["result"] = "Failed"
        self.assertEqual(check.check_authenticated_results(check.test_cases(nodes), selection), [selection])

    def test_selection_checks_the_target_and_class_before_the_mac_job(self):
        check.validate_selection("TalosUITests/TalosLaunchTests/testGuestShoppingListSurvivesRelaunch")
        for path in (
            "TalosUITests/TalosLaunchTests",
            "TalosUITests/TalosLaunchTests/testTypo",
            "TalosAppTests/TalosLaunchTests/testGuestShoppingListSurvivesRelaunch",
        ):
            with self.subTest(path=path), self.assertRaises(ValueError):
                check.validate_selection(path)


if __name__ == "__main__":
    unittest.main()
