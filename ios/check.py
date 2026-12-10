#!/usr/bin/env python3
"""Validate Talos iOS sources and XCTest results."""

import argparse
import codecs
import json
import os
from pathlib import Path
import re
import sys


IOS = Path(__file__).resolve().parent
STRING = r'"(?:[^"\\]|\\.)*"'
TRIVIA = re.compile(r"\s+|//[^\n]*|/\*[\s\S]*?\*/")
ASSIGNMENT = re.compile(rf"({STRING})\s*=\s*({STRING})(\s*;)?")
FORMAT = re.compile(r"%%|%(?:([1-9][0-9]*)\$)?[-+# 0]*\d*(?:\.\d+)?(ll|l|hh|h|z|t|j)?([@diuoxXfFeEgGaAcsp])")
TEST = re.compile(r"^    func (test\w+)\b(?P<body>.*?)(?=^    (?:@\w+|(?:(?:private|fileprivate|static) )*func )|\Z)", re.M | re.S)
XCTEST_TARGETS = {"TalosAppTests": "AppTests", "TalosUITests": "UITests"}
XCTEST_CLASS = re.compile(r"^\s*(?:final )?class (\w+)\s*:\s*XCTestCase\b", re.M)
XCTEST_NAME_PROPERTY = re.compile(r"^[^\S\n]*((?:@?\w+(?:\([^)\n]*\))?[^\S\n]+)*)(?:let|var)[^\S\n]+name\b", re.M)
XCTEST_NAME_EXEMPT = re.compile(r"\b(?:override|static|class)\b")
TEXT_HELPER = re.compile(r'\bfunc (\w+Text)\(_ key: LocalizedStringKey\) -> Text\s*\{\s*(?:return )?Text\(key, tableName: "(\w+)"\)')
TEXT_CALL = re.compile(r'\b(\w+Text)\("([\w.-]+)"\)')
TABLE_CALL = re.compile(r'\bText\("([\w.-]+)",\s*tableName: "(\w+)"\)')
# String.LocalizationValue("prefix.\(value.rawValue)") is read as a format string, not an interpolated key.
DYNAMIC_KEY_FAMILY = re.compile(
    r'\bString\.LocalizationValue\(\s*"((?:[\w-]+\.)+)\\\(\s*[\w.]+\.rawValue\s*\)"\s*\)\s*,\s*table:\s*"(\w+)"')
PUBLIC_TYPE = re.compile(r"^public (?:(?:final|indirect) )?(?:struct|enum|class|actor|protocol|typealias) ([A-Z]\w+)", re.M)
SWIFT_IMPORT = re.compile(r"^[^\S\n]*(?:(?:@\w+|public|package|internal|fileprivate|private) +)*import +", re.M)
TYPE_DECLARATION = re.compile(
    r"^[^\S\n]*((?:(?:@\w+(?:\([^)\n]*\))?|public|open|internal|fileprivate|private|package|final|indirect)[^\S\n]+)*)"
    r"(?:struct|enum|class|actor|protocol|typealias)[^\S\n]+([A-Z]\w*)", re.M)
IPHONE_SHARDS = 3
CONDITIONAL = re.compile(r"^[^\S\n]*#(if|endif)\b", re.M)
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


def localization(path, *, fix=False):
    original = path.read_bytes()
    source = original.decode("utf-8-sig")
    offset = 0
    values = {}
    missing = []
    while offset < len(source):
        if match := TRIVIA.match(source, offset):
            offset = match.end()
            continue
        line = source.count("\n", 0, offset) + 1
        match = ASSIGNMENT.match(source, offset)
        if not match:
            raise ValueError(f"{path}:{line}: expected a quoted key and value followed by ';'")
        key, value = (part[1:-1] for part in match.group(1, 2))
        if key in values:
            raise ValueError(f"{path}:{line}: duplicate localization key {key!r}")
        if match[3] is None:
            if not fix:
                raise ValueError(f"{path}:{line}: missing ';' after {key!r} (repair with ios/check.sh --static --fix)")
            missing.append(match.end())
        values[key] = (line, value)
        offset = match.end()
    if missing:
        for position in reversed(missing):
            source = source[:position] + ";" + source[position:]
        encoding = "utf-8-sig" if original.startswith(codecs.BOM_UTF8) else "utf-8"
        path.write_bytes(source.encode(encoding))
        print(f"{path}: inserted {len(missing)} missing string terminator(s)")
    return values


def check_localizations(*, fix=False):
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
            en, bg = localization(en_path, fix=fix), localization(bg_path, fix=fix)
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
        errors.extend(check_dynamic_localization_keys(app, keys))
    return errors


def check_dynamic_localization_keys(app, keys):
    """Flag interpolated keys passed to String.LocalizationValue when their table has that key family."""
    errors = []
    for path in sorted(app.rglob("*.swift")):
        source = path.read_text()
        for match in DYNAMIC_KEY_FAMILY.finditer(source):
            prefix, table = match.groups()
            if not any(key.startswith(prefix) for key in keys.get(table, ())):
                continue
            line = source.count("\n", 0, match.start()) + 1
            errors.append(
                f"{path}:{line}: String.LocalizationValue treats \"{prefix}\\(...rawValue)\" as a format string; "
                f"build the exact key in a let (let exactKey = \"{prefix}\\(...)\") and pass String.LocalizationValue(exactKey)"
            )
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


def check_core_imports(*, fix=False):
    types = {name for path in (IOS / "Sources" / "TalosCore").rglob("*.swift")
             for name in PUBLIC_TYPE.findall(path.read_text())}
    if not types:
        return ["No public TalosCore types found"]
    symbols = re.compile(r"(?<![\w.])(?:" + "|".join(sorted(types)) + r")\b")
    errors = []
    for folder in ("Talos", "AppTests", "UITests"):
        for path in sorted((IOS / folder).rglob("*.swift")):
            original = path.read_bytes()
            source = original.decode("utf-8-sig")
            code = SWIFT_TRIVIA.sub(lambda match: re.sub(r"[^\r\n]", " ", match[0]), source)
            if any(re.match(r"TalosCore\b", code[entry.end():]) for entry in SWIFT_IMPORT.finditer(code)):
                continue
            if use := symbols.search(code):
                line = code.count("\n", 0, use.start()) + 1
                if fix:
                    # Insert before the first line of code, outside any conditional import block.
                    first_token = len(code) - len(code.lstrip())
                    start = code.rfind("\n", 0, first_token) + 1
                    if source[start:first_token].strip():
                        start = first_token
                    newline = "\r\n" if "\r\n" in source else "\n"
                    updated = source[:start] + "import TalosCore" + newline + source[start:]
                    encoding = "utf-8-sig" if original.startswith(codecs.BOM_UTF8) else "utf-8"
                    path.write_bytes(updated.encode(encoding))
                    print(f"{path}: added 'import TalosCore' for {use[0]}")
                else:
                    errors.append(f"{path}:{line}: add 'import TalosCore' for {use[0]} (repair with ios/check.sh --static --fix)")
    return errors


def top_level_types(source, *, public_only=False):
    """Yield (name, line) for common single-line, unconditional top-level type declarations."""
    code = SWIFT_TRIVIA.sub(lambda match: re.sub(r"[^\r\n]", " ", match[0]), source)
    for match in TYPE_DECLARATION.finditer(code):
        before = code[:match.start()]
        if before.count("{") != before.count("}") or re.search(r"\b(?:file)?private\b", match[1]):
            continue
        if public_only and not re.search(r"\b(?:public|open)\b", match[1]):
            continue
        conditions = [m[1] for m in CONDITIONAL.finditer(before)]
        if conditions.count("if") != conditions.count("endif"):
            continue  # conditional declarations are ambiguous; skip them
        yield match[2], code.count("\n", 0, match.start(2)) + 1


def check_duplicate_types():
    """Report top-level types declared twice in a module or shadowing a public TalosCore type."""
    core = {name for path in (IOS / "Sources" / "TalosCore").rglob("*.swift")
            for name, _ in top_level_types(path.read_text(encoding="utf-8-sig"), public_only=True)}
    modules = [(IOS / folder, True) for folder in ("Talos", "AppTests", "UITests")]
    modules += [(path, False) for path in sorted((IOS / "Sources").glob("*")) if path.is_dir()]
    errors = []
    for folder, is_client in modules:
        seen = {}
        for path in sorted(folder.rglob("*.swift")):
            for name, line in top_level_types(path.read_bytes().decode("utf-8-sig")):
                if name in seen:
                    errors.append(f"{path}:{line}: duplicate type {name} (also {seen[name]})")
                else:
                    seen[name] = f"{path}:{line}"
                    if is_client and name in core:
                        errors.append(f"{path}:{line}: type {name} shadows TalosCore.{name}")
    return errors


def check_xctest_name_properties():
    """XCTestCase already declares name; a direct class-scope let/var name cannot compile."""
    errors = []
    for folder in ("AppTests", "UITests", "Tests"):
        for path in sorted((IOS / folder).rglob("*.swift")):
            source = path.read_text(encoding="utf-8-sig")
            code = SWIFT_TRIVIA.sub(lambda match: re.sub(r"[^\r\n]", " ", match[0]), source)
            for test_class in XCTEST_CLASS.finditer(code):
                opening = code.find("{", test_class.end())
                if opening == -1:
                    continue  # malformed declaration: leave it for Swift syntax diagnostics
                depth = 0
                for closing, character in enumerate(code[opening:], opening):
                    depth += (character == "{") - (character == "}")
                    if depth == 0:
                        break
                body = code[opening:closing + 1]
                for prop in XCTEST_NAME_PROPERTY.finditer(body):
                    if XCTEST_NAME_EXEMPT.search(prop[1]) or body.count("{", 0, prop.start()) - body.count("}", 0, prop.start()) != 1:
                        continue  # override/static/class members and nested or method-local declarations are fine
                    line = code.count("\n", 0, opening + prop.start()) + 1
                    errors.append(
                        f"{path}:{line}: {test_class[1]} inherits XCTestCase.name; rename this property to a specific "
                        f"fixture name such as athleteFixtureName"
                    )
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


def xctest_paths(folder, target):
    return list(dict.fromkeys(
        f"{target}/{name}" for path in sorted((IOS / folder).rglob("*.swift")) for name, _ in xctests_in(path.read_text())
    ))


def iphone_record(label, paths, *, release_checks, auth_fixture):
    return {
        "label": label,
        "only_test": ",".join(paths),
        "auth_fixture": str(int(auth_fixture)),
        "release_checks": release_checks,
    }


def iphone_records(selections):
    fixtures = authenticated_tests()
    if selections or os.environ.get("TALOS_CI_SHARD_FULL") != "1":
        return [iphone_record("iphone", selections, release_checks=not selections,
                              auth_fixture=not selections or not fixtures.isdisjoint(selections))]
    # AppTests share the first shard; UI XCTests are dealt round robin in sorted order.
    shards = [[] for _ in range(IPHONE_SHARDS)]
    shards[0].extend(xctest_paths("AppTests", "TalosAppTests"))
    for index, test in enumerate(sorted(xctest_paths("UITests", "TalosUITests"))):
        shards[index % IPHONE_SHARDS].append(test)
    if not all(shards):
        raise ValueError(f"Full iOS sharding needs at least {IPHONE_SHARDS} XCTests")
    return [
        iphone_record(f"iphone-{number}", paths, release_checks=number == 1,
                      auth_fixture=not fixtures.isdisjoint(paths))
        for number, paths in enumerate(shards, 1)
    ]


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


def validate_selections(specification):
    selections = specification.split(",") if specification else []
    for selection in selections:
        validate_selection(selection)
    if len(set(selections)) != len(selections):
        raise ValueError("Selected XCTest paths must be unique")
    return selections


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
    required = set(only_testing.split(",")) if only_testing else authenticated_tests()
    return sorted(required - passed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--authenticated-results", action="store_true", help="read xcresulttool test JSON from stdin")
    parser.add_argument("--only-testing", default="", help="require these comma-separated XCTest paths")
    parser.add_argument("--selection-only", action="store_true", help="validate only the selected XCTest paths")
    parser.add_argument("--fix", action="store_true", help="repair missing Swift imports and string terminators")
    options = parser.parse_args()
    if options.fix and (options.selection_only or options.authenticated_results):
        parser.error("--fix is only available during source checks")
    try:
        selections = validate_selections(options.only_testing)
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
        errors = (check_localizations(fix=options.fix) + check_core_imports(fix=options.fix) + check_duplicate_types()
                  + check_xctest_name_properties())
        journeys = authenticated_tests()
        if errors:
            parser.exit(1, "\n".join(errors) + "\n")
        if output := os.environ.get("GITHUB_OUTPUT"):
            needs_fixture = not selections or not journeys.isdisjoint(selections)
            matrix = {"include": iphone_records(selections)}
            with Path(output).open("a") as stream:
                stream.write(f"auth_fixture={int(needs_fixture)}\n")
                stream.write(f"iphone_matrix={json.dumps(matrix, separators=(',', ':'))}\n")
        print(f"Localization checks passed. Found {len(journeys)} authenticated UI tests.")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
