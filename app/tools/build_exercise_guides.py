"""Generate Talos's offline technique metadata from its original exercise library."""
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from server.exercise_catalogue import LIBRARY
from server.exercise_guides import GUIDES

# The catalogue's equipment field identifies the main implement. These groups
# encode the actual kit and movement when the main implement alone is insufficient.
MOVEMENTS = {
    'squat': (1, 2, 3, 4, 7, 37),
    'hinge': (5, 6, 38, 39, 42, 77),
    'lunge': (8, 9, 40, 41),
    'hip_extension': (10, 11, 48),
    'leg_curl': (12,), 'leg_extension': (13,),
    'calf_raise': (14, 43, 44),
    'press': (15, 16, 17, 49, 50, 51, 54),
    'dip': (18, 55, 56),
    'overhead': (19, 20, 66),
    'lateral_raise': (21, 65),
    'triceps': (22, 71, 72),
    'vertical_pull': (23, 27, 57, 58, 59),
    'row': (24, 25, 26, 28, 60, 61),
    'rear_delts': (29, 63, 64),
    'curl': (30, 68, 69, 70),
    'core_brace': (31, 74),
    'core_flexion': (32, 76),
    'ankle_mobility': (33,),
    'walk_run': (34, 79),
    'jump_rope': (35,), 'erg_row': (36,),
    'adduction': (45,), 'abduction': (46, 47),
    'fly': (52, 53), 'straight_arm_pull': (62,), 'shrug': (67,),
    'side_brace': (73,), 'rotation_resistance': (75,), 'neck': (78,), 'bike': (80,), 'elliptical': (81,),
}
KIT = {
    1: ('barbell', 'rack'), 2: ('barbell', 'rack'), 10: ('barbell', 'bench'),
    15: ('barbell', 'bench', 'rack'), 16: ('dumbbell', 'bench'),
    18: ('dip_bars',), 24: ('low_bar',), 35: ('jump_rope',),
    36: ('rower',), 49: ('dumbbell', 'bench'), 50: ('barbell', 'bench', 'rack'),
    55: ('assisted_station',), 56: ('dip_bars', 'wearable_weights'),
    58: ('assisted_station',), 59: ('pullup_bar', 'wearable_weights'),
    60: ('dumbbell', 'bench'), 72: ('ez_bar', 'bench'), 77: ('back_extension',),
    79: ('treadmill',), 80: ('exercise_bike',), 81: ('elliptical',),
}
DIAGRAMS = {4: 'squat', 11: 'bridge', 17: 'pushup', 23: 'pullup', 30: 'curl', 31: 'plank',
            39: 'rdl', 40: 'lunge', 57: 'pullup', 68: 'curl'}

def build():
    index = {n: group for group, numbers in MOVEMENTS.items() for n in numbers}
    assert sorted(n for numbers in MOVEMENTS.values() for n in numbers) == list(range(1, len(LIBRARY) + 1))
    # Fail conspicuously if a library edit moves an ordinal used by a visual.
    assert [LIBRARY[n - 1][3]['name_en'] for n in DIAGRAMS] == [
        'Bodyweight squat', 'Glute bridge', 'Push-up', 'Pull-up', 'Dumbbell curl', 'Plank',
        'Dumbbell Romanian deadlift', 'Reverse lunge', 'Chin-up', 'Hammer curl',
    ]
    return [{**info, 'name': name, 'movement': index[n], 'required': KIT.get(n,
             () if info['equipment'] == 'bodyweight' else (info['equipment'],)), 'diagram': DIAGRAMS.get(n),
             'guide': GUIDES[info['name_en']]}
            for n, (name, _, _, info) in enumerate(LIBRARY, 1)]

if __name__ == '__main__':
    target = ROOT / 'app/src/main/assets/exercise-guides.json'
    data = json.dumps(build(), ensure_ascii=False, separators=(',', ':')) + '\n'
    if '--check' in sys.argv:
        assert target.read_text() == data, 'Regenerate exercise guides with python3 app/tools/build_exercise_guides.py'
    else:
        target.write_text(data)
