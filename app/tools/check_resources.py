#!/usr/bin/env python3
"""Check translation coverage, formatting arguments and product wording without extra dependencies.

Covers every strings_*.xml file in values/ and values-bg/ (not only strings.xml), so each package's
own files are checked too. A normal person must understand every word: banned medical wording and
jargon are rejected in both languages.
"""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1] / 'src' / 'main' / 'res'
BANNED = re.compile(r'diagnos|injury|screening|диагноз|скрининг|риск от травм', re.I)


def strings(locale, name):
    return {e.attrib['name']: ''.join(e.itertext()) for e in ET.parse(root / locale / name).getroot()}


en_files = sorted(p.name for p in (root / 'values').glob('strings*.xml'))
bg_files = sorted(p.name for p in (root / 'values-bg').glob('strings*.xml'))
assert en_files == bg_files, (en_files, bg_files)

total = 0
for name in en_files:
    en = strings('values', name)
    bg = strings('values-bg', name)
    assert en.keys() == bg.keys(), (name, en.keys() - bg.keys(), bg.keys() - en.keys())
    for key in en:
        placeholders = lambda s: sorted(re.findall(r'%\d+\$[dsf]', s))
        assert placeholders(en[key]) == placeholders(bg[key]), (name, key)
        for text in (en[key], bg[key]):
            assert not BANNED.search(text), (name, key, text)
    total += len(en)
print(f'{total} strings across {len(en_files)} files: English/Bulgarian keys and format arguments match; wording check passed.')