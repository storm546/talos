"""Every built-in exercise has a complete, plain-language guide in Bulgarian and English."""
import json
import re
import subprocess
import sys
from pathlib import Path

from server.exercise_catalogue import LIBRARY
from server.exercise_guides import GUIDE_FIELDS, GUIDES
from server.test_server import api, auth, template  # noqa: F401 (pytest fixtures)

ROOT = Path(__file__).resolve().parents[1]
# Gym words a beginner would not know. Write the everyday meaning instead.
JARGON = re.compile(r'\b(hinge|hinging|scapula|scapular|valgus|neutral spine|lockout|lock out|rom|range of motion|rpe|'
                    r'glutes?|lats|delts?|quads|traps|brace|bracing|concentric|eccentric|good morning|amrap|'
                    r'diagnos\w*|injury risk)\b', re.IGNORECASE)


def guide_texts(name_en):
    for language, fields in GUIDES[name_en].items():
        for key in GUIDE_FIELDS:
            for text in fields[key] if isinstance(fields[key], list) else [fields[key]]:
                yield language, key, text


def test_every_catalogue_exercise_has_a_complete_guide():
    names = [info['name_en'] for *_, info in LIBRARY]
    assert sorted(GUIDES) == sorted(names), 'Guides must match the catalogue exactly (no missing or unknown exercises)'
    for name, _, _, info in LIBRARY:
        guide = GUIDES[info['name_en']]
        assert set(guide) == {'bg', 'en'}, name
        for language in ('bg', 'en'):
            fields = guide[language]
            assert set(fields) == set(GUIDE_FIELDS), (name, language)
            assert 3 <= len(fields['steps']) <= 5, (name, language)
            assert 1 <= len(fields['mistakes']) <= 4, (name, language)
            assert 2 <= len(info[f'cues_{language}']) <= 4, (name, language)
            assert len(guide['bg']['steps']) == len(guide['en']['steps']), name
        assert info['muscles_primary'] and info['equipment'], name
        for language, key, text in guide_texts(info['name_en']):
            assert text.strip() and len(text) <= 240, (name, language, key)
            assert text.strip()[-1] in '.!?', (name, language, key, text)
        for text in guide['bg']['steps'] + guide['bg']['mistakes'] + [guide['bg']['setup']]:
            assert re.search('[а-я]', text), (name, text)


def test_guides_and_cues_avoid_jargon():
    # Exercise names stay as the catalogue spells them; everything around them must be plain.
    names = sorted({info['name_en'] for *_, info in LIBRARY}, key=len, reverse=True)
    for _, _, _, info in LIBRARY:
        texts = [text for *_, text in guide_texts(info['name_en'])] + info['cues_en'] + info['cues_bg']
        for text in texts:
            plain = text
            for name in names:
                plain = re.sub(re.escape(name), '', plain, flags=re.IGNORECASE)
            assert not JARGON.search(plain), (info['name_en'], text)


def test_app_asset_carries_every_guide():
    subprocess.run([sys.executable, str(ROOT / 'app/tools/build_exercise_guides.py'), '--check'], check=True)
    rows = json.loads((ROOT / 'app/src/main/assets/exercise-guides.json').read_text())
    assert [row['guide'] for row in rows] == [GUIDES[info['name_en']] for *_, info in LIBRARY]


def test_api_serves_guides_by_library_name(api, auth):
    client, _ = api
    assert client.get('/api/exercise-guides').status_code == 401
    guides = client.get('/api/exercise-guides', headers=auth('athlete1')).json()
    assert guides == {name: GUIDES[info['name_en']] for name, _, _, info in LIBRARY}
    stock = [row for row in client.get('/api/exercises', headers=auth('coach')).json() if row['owner_id'] is None]
    assert sum(row['name'] in guides for row in stock) >= 36
