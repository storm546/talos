"""Nutrition hardening (3 December 2026): seeded property checks of the target maths, the guardrails and the
barcode normalisation, plus the program view when saved protein and fat no longer fit the calories.

Property checks use random.Random with a fixed seed, so every run sees the same inputs and a failure repeats.
"""

from datetime import date, timedelta
import math
import random

from server import coaching as co, food_sources as fs, main, training_nutrition as tn
from server.test_server import api, auth, new_user, template, temporary_directory, user_id
from server.test_training_nutrition_api import flat_history, make_athlete, set_program


def test_rounded_targets_add_up_and_stay_in_bounds():
    rng = random.Random(1203)
    checked = 0
    for _ in range(5000):
        goal = rng.choice(co.GOALS)
        rate = 0.0 if goal == "maintain" else rng.uniform(0.01, 2)
        expenditure = {"value_kcal": rng.uniform(800, 6000), "status": "updating"}
        protein, fat = rng.uniform(0, 300), rng.uniform(0, 200)
        try:
            rec = co.program_targets(expenditure, goal, rate, protein, fat, "2026-12-03")
        except ValueError:
            continue
        checked += 1
        target = co.rounded_target(rec)
        assert 500 <= target["calories"] <= 10000
        assert all(isinstance(v, int) and v >= 0 for v in target.values())
        macro_kcal = 4 * target["protein_g"] + 4 * target["carbs_g"] + 9 * target["fat_g"]
        if target["carbs_g"] > 0:
            assert abs(macro_kcal - target["calories"]) <= 2, (rec, target)
        else:  # no room left for carbs: only the rounding of protein and fat can overshoot
            assert macro_kcal - target["calories"] <= 7, (rec, target)
        sign = co.GOAL_SIGN[goal]
        assert sign * (rec["calories"] - expenditure["value_kcal"]) >= 0  # lose never adds, gain never removes
        assert abs(rec["calories"] - expenditure["value_kcal"]) <= co.KCAL_PER_KG * 2 / 7 + 1e-9
    assert checked > 1000


def test_guardrails_hold_for_random_targets():
    rng = random.Random(4)
    for _ in range(5000):
        kcal = rng.randint(1, 10000)
        estimate = rng.choice([None, rng.randint(800, 5000)])
        under_18, staff = rng.random() < 0.5, rng.random() < 0.5
        problem = tn.check_target(kcal, estimate, under_18, staff)
        if kcal < tn.KCAL_FLOOR:
            assert problem is not None  # the floor binds everyone, coaches too
        elif under_18 and not staff:
            assert (problem is None) == (estimate is not None and kcal >= estimate)  # no self-set deficit
        else:
            assert problem is None
        assert problem is None or not any(word in problem.lower() for word in ("diagnos", "injury", "prescri"))


def test_energy_balance_is_positive_or_absent_for_random_logs():
    rng = random.Random(28)
    end = date(2026, 12, 3)
    for _ in range(400):
        days = [(end - timedelta(days=n)).isoformat() for n in range(40)]
        food = {d: rng.choice([None, math.nan, -5, rng.uniform(0, 5000)]) for d in rng.sample(days, rng.randint(0, 40))}
        weighed = rng.sample(days, rng.randint(0, 40))
        trend = {d: rng.uniform(40, 120) for d in weighed}
        result = tn.energy_balance(food, trend, weighed, end)
        assert tn.MIN_WINDOW_DAYS <= result["window_days"] <= tn.WINDOW_DAYS
        if result["available"]:
            assert math.isfinite(result["expenditure_kcal"]) and result["expenditure_kcal"] > 0
            assert result["food_days"] >= tn.MIN_FOOD_DAYS and result["weigh_ins"] >= tn.MIN_WEIGH_INS
        else:
            assert "expenditure_kcal" not in result


def test_protein_range_is_ordered_and_scales():
    rng = random.Random(9)
    for _ in range(500):
        kg = rng.uniform(30, 200)
        low, high = tn.protein_range(kg)
        assert low <= high and abs(low - 1.4 * kg) <= 0.5 and abs(high - 2.0 * kg) <= 0.5


def label(**nutriments):
    return {"product_name": "Bar", "brands": "B", "nutriments": nutriments}


def test_barcode_per_serving_values_are_scaled_to_100_g():
    food = fs.off_food({**label(**{"energy-kcal_serving": 200, "proteins_serving": 10, "carbohydrates_serving": 20,
                                   "fat_serving": 8, "fiber_serving": 2, "salt_serving": 0.5}),
                        "serving_size": "40 g"}, "123")
    assert (food["kcal"], food["protein_g"], food["carbs_g"], food["fat_g"], food["fibre_g"]) == (500, 25, 50, 20, 5)
    assert food["servings"] == [{"label": "40 g", "grams": 40.0}]
    assert round(food["nutrients"]["sodium"]) == 500  # 1.25 g salt per 100 g = 500 mg sodium
    # Per-serving values with no serving weight cannot be scaled: the label counts as incomplete.
    assert fs.off_food(label(**{"energy-kcal_serving": 200, "proteins_serving": 10, "carbohydrates_serving": 20,
                                "fat_serving": 8}), "123") is None
    # Per-100 g values win over per-serving ones.
    both = fs.off_food({**label(**{"energy-kcal_100g": 100, "proteins_100g": 1, "carbohydrates_100g": 2, "fat_100g": 3,
                                   "energy-kcal_serving": 999}), "serving_size": "50 g"}, "1")
    assert both["kcal"] == 100


def test_barcode_energy_in_kilojoules_and_impossible_labels():
    kj = fs.off_food(label(energy_100g=418.4, proteins_100g=1, carbohydrates_100g=2, fat_100g=3), "1")
    assert kj["kcal"] == 100
    assert fs.off_food(label(**{"energy-kcal_100g": 400, "proteins_100g": 60, "carbohydrates_100g": 50,
                                "fat_100g": 5}), "1") is None  # 115 g of macros in 100 g
    missing_fibre = fs.off_food(label(**{"energy-kcal_100g": 40, "proteins_100g": 1, "carbohydrates_100g": 9,
                                         "fat_100g": 0}), "1")
    assert missing_fibre["fibre_g"] == 0 and "fiber" not in missing_fibre["nutrients"]  # stored 0, shown unknown
    # A label with no carbohydrate line (seen on a real yoghurt) derives it from energy: (105 - 4*5.8 - 9*1.6) / 4.
    no_carbs = fs.off_food(label(**{"energy-kcal_100g": 105, "proteins_100g": 5.8, "fat_100g": 1.6}), "1")
    assert no_carbs["carbs_g"] == 16.85
    assert fs.off_food(label(**{"energy-kcal_100g": 105, "proteins_100g": 5.8}), "1") is None  # two missing


def test_program_view_survives_protein_and_fat_that_no_longer_fit(api, auth):
    client, path = api
    uid, head = make_athlete(client, auth, "fit@demo.test")
    flat_history(client, path, uid, head)
    assert set_program(client, head, uid, "maintain", 0.0, protein_g=150, fat_g=50).status_code == 200
    with main.database(path) as db:  # as if the expenditure had dropped below what protein and fat need
        db.execute("UPDATE coaching_programs SET protein_g = 400, fat_g = 200 WHERE athlete_id = ?", (uid,))
    view = client.get(f"/api/athletes/{uid}/nutrition/program", headers=head)
    assert view.status_code == 200, view.text
    assert view.json()["program"] is None and "exceed" in view.json()["guardrail"]
    target = client.get(f"/api/athletes/{uid}/nutrition/target", headers=head).json()["target"]
    assert target["kcal"] == 2000  # the last applied target stays


def test_program_target_macros_add_up_through_the_api(api, auth):
    client, path = api
    uid, head = make_athlete(client, auth, "sum@demo.test")
    flat_history(client, path, uid, head)
    saved = set_program(client, head, uid, "lose", 0.33, protein_g=151.6, fat_g=55.4)
    assert saved.status_code == 200, saved.text
    target = saved.json()["program"]["recommended_target"]
    assert abs(4 * target["protein_g"] + 4 * target["carbs_g"] + 9 * target["fat_g"] - target["calories"]) <= 2


def test_weight_trend_single_weigh_in_and_a_3_kg_outlier():
    from server.weight_trend import daily_trend
    assert daily_trend([("2026-11-01", 70.0)]) == []  # one weigh-in gives no trend, the target uses the reading
    rows = [(f"2026-11-{d:02d}", 70.0) for d in range(1, 29)]
    rows[14] = (rows[14][0], 73.0)  # a single 3 kg jump in the middle of a stable month
    assert max(abs(t["trend_kg"] - 70.0) for t in daily_trend(rows)) < 0.1
