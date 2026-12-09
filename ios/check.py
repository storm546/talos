#!/usr/bin/env python3
"""Validate Talos iOS sources and XCTest results."""

import argparse
import json
import os
from pathlib import Path
import re
import sys


IOS = Path(__file__).resolve().parent
STRING = r'"(?:[^"\\]|\\.)*"'
TRIVIA = re.compile(r"\s+|//[^\n]*|/\*[\s\S]*?\*/")
ASSIGNMENT = re.compile(rf"({STRING})\s*=\s*({STRING})\s*;")
FORMAT = re.compile(r"%%|%(?:([1-9][0-9]*)\$)?[-+# 0]*\d*(?:\.\d+)?(ll|l|hh|h|z|t|j)?([@diuoxXfFeEgGaAcsp])")
TEST = re.compile(r"^    func (test\w+)\b(?P<body>.*?)(?=^    (?:@\w+|(?:(?:private|fileprivate|static) )*func )|\Z)", re.M | re.S)
XCTEST_TARGETS = {"TalosAppTests": "AppTests", "TalosUITests": "UITests"}
XCTEST_CLASS = re.compile(r"^\s*(?:final )?class (\w+)\s*:\s*XCTestCase\b", re.M)
TEXT_HELPER = re.compile(r'\bfunc (\w+Text)\(_ key: LocalizedStringKey\) -> Text\s*\{\s*(?:return )?Text\(key, tableName: "(\w+)"\)')
TEXT_CALL = re.compile(r'\b(\w+Text)\("([\w.-]+)"\)')
TABLE_CALL = re.compile(r'\bText\("([\w.-]+)",\s*tableName: "(\w+)"\)')
PUBLIC_TYPE = re.compile(r"^public (?:(?:final|indirect) )?(?:struct|enum|class|actor|protocol|typealias) ([A-Z]\w+)", re.M)
CORE_IMPORT = re.compile(r"^\s*(?:@testable )?import TalosCore\b", re.M)
SWIFT_TRIVIA = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|' + STRING)


def arguments(value):
    """Use argument position so translations can reorder substitutions."""
    result = {}
    next_position = 1
    for match in FORMAT.finditer(value):
        if match[0] == "%%":
            continue
        position, length, kind = match.groups()
        index = int(position) if position else next_position
        if not position:
            next_position += 1
        specifier = (length or "") + kind
        if index in result and result[index] != specifier:
            raise ValueError(f"argument {index} uses conflicting format specifiers")
        result[index] = specifier
    return result


def localization(path):
    source = path.read_text(encoding="utf-8-sig")
    offset = 0
    values = {}
    while offset < len(source):
        if match := TRIVIA.match(source, offset):
            offset = match.end()
            continue
        line = source.count("\n", 0, offset) + 1
        match = ASSIGNMENT.match(source, offset)
        if not match:
            raise ValueError(f"{path}:{line}: expected a quoted key and value followed by ';'")
        key, value = (part[1:-1] for part in match.groups())
        if key in values:
            raise ValueError(f"{path}:{line}: duplicate localization key {key!r}")
        values[key] = (line, value)
        offset = match.end()
    return values


def check_localizations():
    app = IOS / "Talos"
    tables = [{p.name: p for p in (app / f"{language}.lproj").glob("*.strings")}
              for language in ("en", "bg")]
    english, bulgarian = tables
    errors = []
    keys = {}
    for name in sorted(english.keys() ^ bulgarian.keys()):
        folder = "bg.lproj" if name in english else "en.lproj"
        errors.append(f"{app / folder / name}: missing localization table")
    for name in sorted(english.keys() & bulgarian.keys()):
        en_path, bg_path = english[name], bulgarian[name]
        try:
            en, bg = localization(en_path), localization(bg_path)
        except ValueError as error:
            errors.append(str(error))
            continue
        keys[en_path.stem] = en.keys()
        for key in sorted(en.keys() ^ bg.keys()):
            path = bg_path if key in en else en_path
            errors.append(f"{path}: missing localization key {key!r}")
        for key in sorted(en.keys() & bg.keys()):
            en_line, en_value = en[key]
            bg_line, bg_value = bg[key]
            try:
                signature = arguments(key)
                if arguments(en_value) != signature:
                    errors.append(f"{en_path}:{en_line}: format arguments differ from key {key!r}")
                if arguments(bg_value) != signature:
                    errors.append(f"{bg_path}:{bg_line}: format arguments differ from key {key!r}")
            except ValueError as error:
                errors.append(f"{name}, {key!r}: {error}")
    if not english or not bulgarian:
        errors.append("Both English and Bulgarian localization directories must contain string tables")
    if not errors:
        errors.extend(check_literal_localizations(app, keys))
    return errors


def check_literal_localizations(app, keys):
    sources = {path: path.read_text() for path in app.rglob("*.swift")}
    helpers = {}
    for source in sources.values():
        for name, table in TEXT_HELPER.findall(source):
            helpers.setdefault(name, set()).add(table)

    errors = []
    for path, source in sources.items():
        calls = [(match.start(), *match.groups()) for match in TABLE_CALL.finditer(source)]
        for match in TEXT_CALL.finditer(source):
            tables = helpers.get(match[1], ())
            if len(tables) == 1:
                calls.append((match.start(), match[2], next(iter(tables))))
        for offset, key, table in sorted(calls):
            if key not in keys.get(table, ()):
                line = source.count("\n", 0, offset) + 1
                errors.append(f"{path}:{line}: missing localization {table}/{key}")
    return errors


def check_core_imports():
    types = {name for path in (IOS / "Sources" / "TalosCore").rglob("*.swift")
             for name in PUBLIC_TYPE.findall(path.read_text())}
    if not types:
        return ["No public TalosCore types found"]
    symbols = re.compile(r"(?<![\w.])(?:" + "|".join(sorted(types)) + r")\b")
    errors = []
    for folder in ("Talos", "AppTests", "UITests"):
        for path in (IOS / folder).rglob("*.swift"):
            source = path.read_text()
            if CORE_IMPORT.search(source):
                continue
            code = SWIFT_TRIVIA.sub(lambda match: "\n" * match[0].count("\n"), source)
            if use := symbols.search(code):
                line = code.count("\n", 0, use.start()) + 1
                errors.append(f"{path}:{line}: add 'import TalosCore' for {use[0]}")
    return errors


def xctests_in(source):
    declarations = XCTEST_CLASS.split(source)
    for name, body in zip(declarations[1::2], declarations[2::2]):
        for match in TEST.finditer(body):
            yield f"{name}/{match[1]}", match["body"]


def authenticated_tests():
    tests = set()
    fixtures = re.compile(r"\bAuthenticatedFixture\s*\(")
    for path in (IOS / "UITests").rglob("*.swift"):
        source = path.read_text()
        identified = 0
        for test, body in xctests_in(source):
            if calls := len(fixtures.findall(body)):
                tests.add(f"TalosUITests/{test}")
                identified += calls
        if identified != len(fixtures.findall(source)):
            raise ValueError(f"{path}: authenticated fixture use found outside a discoverable XCTest method")
    if not tests:
        raise ValueError("No authenticated UI tests discovered")
    return tests


def validate_selection(selection):
    parts = selection.split("/")
    if len(parts) != 3 or parts[0] not in XCTEST_TARGETS:
        raise ValueError(f"{selection!r}: use an XCTest path in the form Target/Class/testMethod")
    target, test_class, method = parts
    test = f"{test_class}/{method}"
    for path in (IOS / XCTEST_TARGETS[target]).rglob("*.swift"):
        if any(name == test for name, _ in xctests_in(path.read_text())):
            return
    raise ValueError(f"{selection!r}: no such XCTest in this checkout")


def test_cases(nodes, target="", suite=""):
    for node in nodes:
        kind = node.get("nodeType", "")
        name = node.get("name", "").partition("(")[0]
        if kind == "Test Case":
            yield "/".join((target, suite, name)), node.get("result", "Unknown")
            continue
        yield from test_cases(
            node.get("children", ()),
            name if name in XCTEST_TARGETS else target,
            name if kind == "Test Suite" else suite,
        )


def check_authenticated_results(cases, only_testing=""):
    passed = {path for path, result in cases if result == "Passed"}
    required = {only_testing} if only_testing else authenticated_tests()
    return sorted(required - passed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--authenticated-results", action="store_true", help="read xcresulttool test JSON from stdin")
    parser.add_argument("--only-testing", default="", help="require the selected XCTest method to have passed")
    parser.add_argument("--selection-only", action="store_true", help="validate only the selected XCTest path")
    options = parser.parse_args()
    try:
        if options.only_testing:
            validate_selection(options.only_testing)
        if options.selection_only:
            return
        if options.authenticated_results:
            cases = list(test_cases(json.load(sys.stdin).get("testNodes", ())))
            missing = set(check_authenticated_results(cases, options.only_testing))
            report = [f"{result}: {path}" for path, result in cases
                      if result not in {"Passed", "Skipped"} or path in missing]
            report.extend(f"No result: {path}" for path in sorted(missing - {path for path, _ in cases}))
            if report:
                if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
                    with Path(summary).open("a") as stream:
                        stream.write("### Talos XCTest failures\n\n")
                        stream.writelines(f"- {line}\n" for line in report)
                parser.exit(1, "\n".join(report) + "\n")
            print("Authenticated iOS tests passed.")
            return
        errors = check_localizations() + check_core_imports()
        journeys = authenticated_tests()
        if errors:
            parser.exit(1, "\n".join(errors) + "\n")
        if output := os.environ.get("GITHUB_OUTPUT"):
            needs_fixture = not options.only_testing or options.only_testing in journeys
            with Path(output).open("a") as stream:
                stream.write(f"auth_fixture={int(needs_fixture)}\n")
        print(f"Localization checks passed. Found {len(journeys)} authenticated UI tests.")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
