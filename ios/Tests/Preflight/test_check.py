import codecs
import os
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

    def test_repairs_missing_string_terminators_without_rewriting_translations(self):
        with tempfile.TemporaryDirectory() as root:
            file = Path(root) / "Example.strings"
            original = codecs.BOM_UTF8 + '"first" = "Едно" // First\r\n"second" = "Две"'.encode()
            file.write_bytes(original)
            with self.assertRaisesRegex(ValueError, "Example.strings:1: missing"):
                check.localization(file)
            self.assertEqual(file.read_bytes(), original)
            with patch("builtins.print") as report:
                check.localization(file, fix=True)
                report.assert_called_once()
            expected = codecs.BOM_UTF8 + '"first" = "Едно"; // First\r\n"second" = "Две";'.encode()
            self.assertEqual(file.read_bytes(), expected)
            check.localization(file, fix=True)
            self.assertEqual(file.read_bytes(), expected)

    def test_repair_leaves_ambiguous_string_table_intact(self):
        with tempfile.TemporaryDirectory() as root:
            file = Path(root) / "Example.strings"
            original = b'"key" = "One"\n"key" = "Two";\n'
            file.write_bytes(original)
            with self.assertRaisesRegex(ValueError, "Example.strings:2: duplicate"):
                check.localization(file, fix=True)
            self.assertEqual(file.read_bytes(), original)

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

    def test_interpolated_localization_value_key_family_is_reported(self):
        with tempfile.TemporaryDirectory() as root:
            app = Path(root)
            (app / "Example.swift").write_text(
                'let exactKey = "prefs.age.\\(band.rawValue)"\n'
                'String(localized: String.LocalizationValue(exactKey), table: "Example")\n'
                'String(localized: String.LocalizationValue("prefs.age.\\(band.rawValue)"), table: "Example")\n'
                'String(localized: String.LocalizationValue("prefs.age.unspecified"), table: "Example")\n'
                'String(localized: String.LocalizationValue("missing.kind.\\(kind.rawValue)"), table: "Example")\n'
                'String(localized: "prefs.count \\(count)", table: "Example")\n'
            )
            errors = check.check_dynamic_localization_keys(app, {"Example": {"prefs.age.unspecified"}})
            self.assertEqual(len(errors), 1, errors)
            self.assertIn("Example.swift:3: String.LocalizationValue treats", errors[0])
            self.assertIn("exactKey", errors[0])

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
            original = codecs.BOM_UTF8 + (
                '/* Example\r\nimport TalosCore */\r\n'
                '#if TALOS_CAMERA\r\nlet value: FieldMeasurement? = nil\r\n#endif\r\n'
            ).encode()
            source.write_bytes(original)
            self.assertIn("Capture.swift:4: add 'import TalosCore' for FieldMeasurement", check.check_core_imports()[0])
            self.assertEqual(source.read_bytes(), original)
            with patch("builtins.print") as report:
                self.assertEqual(check.check_core_imports(fix=True), [])
                report.assert_called_once()
            expected = original.replace(b"#if TALOS_CAMERA", b"import TalosCore\r\n#if TALOS_CAMERA")
            self.assertEqual(source.read_bytes(), expected)
            self.assertEqual(check.check_core_imports(), [])
            self.assertEqual(check.check_core_imports(fix=True), [])
            self.assertEqual(source.read_bytes(), expected)

    def test_duplicate_top_level_types_are_reported(self):
        with tempfile.TemporaryDirectory() as root, patch.object(check, "IOS", Path(root)):
            core = Path(root) / "Sources" / "TalosCore"
            other = Path(root) / "Sources" / "Other"
            app = Path(root) / "Talos"
            tests = Path(root) / "AppTests"
            for folder in (core, other, app, tests):
                folder.mkdir(parents=True)
            (core / "Starter.swift").write_text(
                "public struct StarterTopic {}\n"
                "#if DEBUG\npublic struct CoreFlagged {}\n#endif\n"
            )
            (other / "Starter.swift").write_text("struct Shared {}\n")
            (tests / "Starter.swift").write_text("struct Shared {}\n")
            (app / "A.swift").write_text(
                "struct Local {\n    struct Nested {}\n}\n"
                'let text = "struct Quoted {}" // struct Commented {}\n'
                "private struct Hidden {}\n"
                "#if DEBUG\nstruct Flagged {}\n#endif\n"
                "public struct StarterTopic {}\n"
            )
            (app / "B.swift").write_text(
                "enum Other {\n    struct Local {}\n}\n"
                "private struct Hidden {}\n"
                "#if !DEBUG\nstruct Flagged {}\n#endif\n"
                "final class Local {}\n"
                "struct CoreFlagged {}\n"
            )
            errors = check.check_duplicate_types()
            self.assertEqual(len(errors), 2, errors)
            self.assertIn("A.swift:9: type StarterTopic shadows TalosCore.StarterTopic", errors[0])
            self.assertIn("B.swift:8: duplicate type Local (also", errors[1])

    def test_xctest_class_scope_name_property_is_reported(self):
        with tempfile.TemporaryDirectory() as root, patch.object(check, "IOS", Path(root)):
            tests = Path(root) / "AppTests"
            tests.mkdir()
            (tests / "ExampleTests.swift").write_text(
                "final class ExampleTests: XCTestCase {\n"
                '    let name = "stored"\n'
                "    var name: String { \"computed\" }\n"
                '    override var name: String { "allowed" }\n'
                "    struct Support {\n"
                "        let name: String\n"
                "    }\n"
                "    func testLocal() {\n"
                '        let name = "local"\n'
                "    }\n"
                "}\n"
                "final class PlainTests {\n"
                '    let name = "not XCTest"\n'
                "}\n"
            )
            (tests / "MissingBraceTests.swift").write_text(
                "final class MissingBraceTests: XCTestCase\n"
                '    let name = "unbraced"\n'
            )
            errors = check.check_xctest_name_properties()
            self.assertEqual(len(errors), 2, errors)
            self.assertIn("ExampleTests.swift:2: ExampleTests inherits XCTestCase.name", errors[0])
            self.assertIn("athleteFixtureName", errors[0])
            self.assertIn("ExampleTests.swift:3: ExampleTests inherits XCTestCase.name", errors[1])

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


    def test_batch_selection_requires_all_unique_tests_to_pass(self):
        guest = "TalosUITests/TalosLaunchTests/testGuestShoppingListSurvivesRelaunch"
        athlete = "TalosUITests/TalosToolUITests/testCheckInURLContinuesAfterSignIn"
        selection = f"{guest},{athlete}"
        self.assertEqual(check.validate_selections(selection), [guest, athlete])
        self.assertEqual(check.check_authenticated_results([(guest, "Passed"), (athlete, "Skipped")], selection),
                         [athlete])
        self.assertEqual(check.check_authenticated_results([(guest, "Passed"), (athlete, "Passed")], selection), [])
        for invalid in (f"{guest},", f"{guest},{guest}", f"{guest},TalosUITests/TalosToolUITests/testTypo"):
            with self.subTest(invalid=invalid):
                with self.assertRaises(ValueError):
                    check.validate_selections(invalid)

    def test_full_iphone_shards_cover_each_xctest_once(self):
        with tempfile.TemporaryDirectory() as root, patch.object(check, "IOS", Path(root)), \
                patch.dict(os.environ, {"TALOS_CI_SHARD_FULL": "1"}):
            app = Path(root) / "AppTests"
            tests = Path(root) / "UITests"
            app.mkdir()
            tests.mkdir()
            (app / "ExampleTests.swift").write_text(
                "final class ExampleTests: XCTestCase {\n    func testUnit() {\n    }\n}\n")
            (tests / "ExampleUITests.swift").write_text(
                "final class ExampleUITests: XCTestCase {\n"
                "    func testFixture() throws {\n        let fixture = try AuthenticatedFixture(self)\n    }\n"
                "    func testPlainTwo() {\n    }\n"
                "    func testPlainOne() {\n    }\n"
                "    func testPlainThree() {\n    }\n"
                "}\n")
            records = check.iphone_records([])
        self.assertEqual([record["label"] for record in records], ["iphone-1", "iphone-2", "iphone-3"])
        self.assertEqual([record["release_checks"] for record in records], [True, False, False])
        self.assertEqual([record["auth_fixture"] for record in records], ["1", "0", "0"])
        self.assertEqual(records[0]["only_test"], ",".join((
            "TalosAppTests/ExampleTests/testUnit",
            "TalosUITests/ExampleUITests/testFixture",
            "TalosUITests/ExampleUITests/testPlainTwo",
        )))
        covered = [path for record in records for path in record["only_test"].split(",")]
        self.assertEqual(sorted(covered), sorted(set(covered)))
        self.assertEqual(len(covered), 5)
        self.assertIn("TalosUITests/ExampleUITests/testPlainOne", records[1]["only_test"].split(","))
        self.assertIn("TalosUITests/ExampleUITests/testPlainThree", records[2]["only_test"].split(","))

    def test_explicit_selection_keeps_a_single_iphone_record(self):
        selection = "TalosUITests/TalosLaunchTests/testGuestShoppingListSurvivesRelaunch"
        with patch.dict(os.environ, {"TALOS_CI_SHARD_FULL": "1"}), \
                patch.object(check, "authenticated_tests", return_value={selection}):
            records = check.iphone_records([selection])
        self.assertEqual(records, [{
            "label": "iphone", "only_test": selection, "auth_fixture": "1", "release_checks": False,
        }])


if __name__ == "__main__":
    unittest.main()
