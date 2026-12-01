"""Exercise catalogue data, upgrade and privacy contracts (SPEC 10.10)."""

import json
import sqlite3

import pytest

from server import main, programs_api
from server.test_assistant import calls, chat, fake_model, results
from server.test_server import api, auth, template, user_id
from server.test_training_nutrition_api import SET, audit_actions, day, make_athlete
from server.training_nutrition_api import ExerciseBody

PATH = '/api/exercises'
BODY = {'name': 'Пробно дърпане', 'kind': 'strength', 'muscles_primary': ['upper_back'],
        'muscles_secondary': ['lats'], 'equipment': 'cable', 'measure': 'weight_reps'}


def test_all_library_entries_have_valid_full_metadata():
    assert 75 <= len(programs_api.LIBRARY) <= 85
    for name, kind, lower, fields in programs_api.LIBRARY:
        item = ExerciseBody(name=name, kind=kind, lower_body=bool(lower), **fields)
        assert item.muscles_primary and item.equipment and item.measure and item.name_en
        assert 2 <= len(item.cues_bg) == len(item.cues_en) <= 3


def test_upgrade_v1_preserves_ids_deleted_names_and_custom_metadata(tmp_path):
    path = tmp_path / 'old.db'
    with sqlite3.connect(path) as old:
        old.executescript('''
            CREATE TABLE clubs(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE);
            INSERT INTO clubs VALUES(1, 'Old club');
            CREATE TABLE club_library(club_id INTEGER PRIMARY KEY REFERENCES clubs(id) ON DELETE CASCADE);
            INSERT INTO club_library VALUES(1);
            CREATE TABLE exercises(id INTEGER PRIMARY KEY, club_id INTEGER NOT NULL REFERENCES clubs(id),
                name TEXT NOT NULL, kind TEXT NOT NULL, lower_body INTEGER NOT NULL, UNIQUE(club_id, name));
            CREATE TABLE legacy_use(exercise_id INTEGER REFERENCES exercises(id));
            INSERT INTO legacy_use VALUES(1);
        ''')
        old.executemany('INSERT INTO exercises(club_id, name, kind, lower_body) VALUES(1, ?, ?, ?)',
                        [row[:3] for row in programs_api.LIBRARY[:programs_api.V1_SIZE]])
        old.execute("DELETE FROM exercises WHERE name = 'Фейс пул'")
        old.execute("INSERT INTO exercises VALUES (1000, 1, 'КРОСТРЕНАЖОР', 'conditioning', 0)")

    main.init_db(path)
    with main.database(path) as db:
        assert db.execute('SELECT version FROM club_library').fetchone()[0] == 2
        assert not db.execute('PRAGMA foreign_key_check').fetchall()
        items = {row['name']: row for row in db.execute('SELECT * FROM exercises')}
        assert len(items) == len(programs_api.LIBRARY) - 1
        assert 'Фейс пул' not in items and 'Кростренажор' not in items
        assert items['КРОСТРЕНАЖОР']['equipment'] == 'cardio_machine' and items['КРОСТРЕНАЖОР']['id'] == 1000
        squat = items['Клякане със щанга']
        assert squat['id'] == 1 and squat['name_en'] == 'Back squat' and 'quads' in json.loads(squat['muscles_primary'])
        db.execute("UPDATE exercises SET equipment = 'other' WHERE id = 1")
        db.execute('UPDATE club_library SET version = 1')
    main.init_db(path)
    with main.database(path) as db:
        assert db.execute('SELECT equipment FROM exercises WHERE id = 1').fetchone()[0] == 'other'
        db.execute("DELETE FROM exercises WHERE name = 'Качване на пейка'")
    main.init_db(path)
    with main.database(path) as db:
        assert db.execute('SELECT COUNT(*) FROM exercises').fetchone()[0] == len(items) - 1
        assert db.execute('SELECT exercise_id FROM legacy_use').fetchone()[0] == 1


def test_filters_combine_and_match_secondary_and_both_names(api, auth):
    client, _ = api
    coach = auth('coach')
    response = client.get(PATH, params={'muscle': 'lats', 'equipment': 'cable'}, headers=coach)
    assert response.status_code == 200
    assert {row['name'] for row in response.json()} >= {'Вертикален скрипец', 'Хоризонтален скрипец'}
    assert all(row['equipment'] == 'cable' for row in response.json())
    created = client.post(PATH, json=BODY, headers=coach).json()
    assert created['id'] in {row['id'] for row in client.get(PATH, headers=coach,
        params={'muscle': 'lats', 'equipment': 'cable', 'q': 'ПРОБНО'}).json()}
    assert client.get(PATH, params={'q': 'LAT PULLDOWN'}, headers=coach).json()[0]['cues_en']


def test_private_scope_mutations_and_promotion(api, auth):
    client, path = api
    athlete, other, coach, foreign = [auth(role) for role in ('athlete1', 'athlete2', 'coach', 'coach2')]
    _, unconsented = make_athlete(client, auth, consent=False)
    assert client.post(PATH, json=BODY, headers=unconsented).status_code == 403
    response = client.post(PATH, json=BODY, headers=athlete)
    assert response.status_code == 201
    private = response.json()
    assert private['owner_id'] == user_id(path, 'athlete1') and private['owner_name']
    endpoint = f'{PATH}/{private["id"]}'
    for actor in (athlete, coach):
        assert client.get(PATH, params={'q': BODY['name']}, headers=actor).json() == [private]
        assert client.post(PATH, json={**BODY, 'name': BODY['name'].upper()}, headers=actor).status_code == 409
    for actor in (other, foreign):
        assert client.get(PATH, params={'q': BODY['name']}, headers=actor).json() == []
        assert client.patch(endpoint, json={'equipment': 'band'}, headers=actor).status_code == 404
        assert client.delete(endpoint, headers=actor).status_code == 404
    assert client.patch(endpoint, json={'equipment': 'band'}, headers=coach).status_code == 403
    assert client.delete(endpoint, headers=coach).status_code == 403
    assert client.post(endpoint + '/share', headers=foreign).status_code == 404
    assert client.post(endpoint + '/share', headers=athlete).status_code == 403
    other_private = client.post(PATH, json=BODY, headers=other)
    assert other_private.status_code == 201
    assert client.post(endpoint + '/share', headers=coach).status_code == 409
    assert client.delete(f'{PATH}/{other_private.json()["id"]}', headers=other).status_code == 204
    assert client.patch(endpoint, json={'equipment': 'band'}, headers=athlete).json()['equipment'] == 'band'
    assert client.post(endpoint + '/share', headers=coach).json()['owner_id'] is None
    assert client.patch(endpoint, json={'muscles_primary': ['lats']}, headers=coach).json()['muscles_primary'] == ['lats']
    assert client.patch(endpoint, json={'name': 'FORBIDDEN'}, headers=athlete).status_code == 403
    assert client.get(PATH, params={'q': BODY['name']}, headers=other).json()[0]['id'] == private['id']
    assert {'exercise_changed', 'exercise_shared'} <= set(audit_actions(client, auth))


@pytest.mark.parametrize('bad', [{'muscles_primary': ['not_a_muscle']}, {'equipment': 'rings'}, {'measure': 'hours'},
                                  {'cues_bg': ['x' * 121]}, {'cues_en': ['cue'] * 5}, {'owner_id': 7}])
def test_invalid_metadata_is_rejected(api, auth, bad):
    client, _ = api
    coach = auth('coach')
    assert client.post(PATH, json={**BODY, **bad}, headers=coach).status_code == 422
    exercise = client.post(PATH, json=BODY, headers=coach).json()
    assert client.patch(f'{PATH}/{exercise["id"]}', json=bad, headers=coach).status_code == 422


def test_private_references_conflict_export_and_erase(api, auth):
    client, path = api
    athlete, other, coach = [auth(role) for role in ('athlete1', 'athlete2', 'coach')]
    exercise = client.post(PATH, json=BODY, headers=athlete).json()
    exercise_id = exercise['id']
    set_body = {**SET, 'exercise_id': exercise_id, 'day': day()}
    items = [{'exercise_id': exercise_id, 'sets': 1, 'reps': 5}]
    template = {'title': 'Custom private template', 'items': items}
    assert client.post('/api/set-logs', json=set_body, headers=other).status_code == 422
    assert client.post('/api/set-logs', json=set_body, headers=athlete).status_code == 201
    assert client.post('/api/workout-templates', json=template, headers=other).status_code == 422
    assert client.post('/api/workout-templates', json=template, headers=coach).status_code == 422
    assert client.post('/api/workout-templates', json=template, headers=athlete).status_code == 201
    assert client.delete(f'{PATH}/{exercise_id}', headers=athlete).status_code == 409
    mine = client.get('/api/me/export', headers=athlete).json()['exercises']
    assert next(row for row in mine if row['id'] == exercise_id)['muscles_secondary'] == ['lats']
    assert client.get('/api/me/export', headers=other).json()['exercises'] == []
    assert client.delete('/api/me/data', headers=athlete).status_code == 204
    with main.database(path) as db:
        assert db.execute('SELECT id FROM exercises WHERE id = ?', (exercise_id,)).fetchone() is None
        assert not db.execute('PRAGMA foreign_key_check').fetchall()


@pytest.mark.parametrize('external_primary', [True, False])
def test_external_assistant_catalogue_filters_and_excludes_minor_entries(api, auth, fake_model, monkeypatch, external_primary):
    client, _ = api
    admin = auth('admin')
    minor = auth('athlete7')
    private = client.post(PATH, json={**BODY, 'name': 'Private minor exercise'}, headers=minor).json()
    shared = client.post(PATH, json={**BODY, 'name': 'Shared minor exercise'}, headers=minor).json()
    assert client.post(f'{PATH}/{shared["id"]}/share', headers=admin).status_code == 200
    if external_primary:
        monkeypatch.setenv('JUMPSCAN_LLM_URL', 'https://example.test/v1')
    else:
        monkeypatch.setenv('JUMPSCAN_LLM_FALLBACK', 'https://example.test/v1|fallback')
    observed = fake_model(calls(('list_exercises', {'muscle': 'lats', 'equipment': 'cable'})), 'Done.')
    assert chat(client, admin, 'What can I do for back with a cable?').status_code == 200
    assert {tool['function']['name'] for tool in observed[0][1]} == {'list_exercises', 'team_summaries'}
    rows = results(observed)[0]['data']
    assert all(row['equipment'] == 'cable' for row in rows)
    assert any(row['name'] == 'Вертикален скрипец' and row['muscles_primary'] == ['lats'] for row in rows)
    assert {private['id'], shared['id']}.isdisjoint(row['id'] for row in rows)
