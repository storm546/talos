"""Personal records and the club leaderboard (SPEC 8), computed from stored jumps, set logs and form sets.

`init_schema(db)` is called from `main.init_db`; `install(app, h)` from `main.create_app`, where `h` is the
main module (auth, scope and audit helpers are reused).
"""

from datetime import datetime, timedelta, timezone
import json
from math import log
from typing import Annotated, Literal

from fastapi import Depends, HTTPException, Query
from pydantic import BaseModel, ConfigDict

from .input_bounds import SQLITE_MAX, SqlitePath

# measure: (jump field, unit, decimals used for display and for ranking ties)
JUMP_MEASURES = {"jump_height": ("jump_height_cm", "cm", 1), "flight_time": ("flight_time_ms", "ms", 0)}
# Leaderboard measures that are not jumps: (unit, decimals). Active days counts any day with logged training.
TRAINING_MEASURES = {"active_days": ("days", 0), "volume": ("kg", 0)}
EPLEY_MAX_REPS = 10
NEW_RECORD_DAYS = 7
# Smallest detectable change (MDC95 = 1.96 x sqrt 2 x typical error) per view and measure: the one table that decides
# when a jump beats a record. From the Wave 6B repeatability analysis of the app's automatic results on nine Twente
# subjects at 33 fps (core/VALIDATION.md, experiment 5). No faster capture has been measured, so every frame-rate class
# uses these numbers. The front height value is large partly because a few matched jumps had big timing errors.
SMALLEST_CHANGE = {"front": {"jump_height": 11.3, "flight_time": 96.6}, "side": {"jump_height": 5.1, "flight_time": 58.2}}
FPS_CLASSES = (30, 60, 120, 240, 480)


def init_schema(db):
    columns = {row["name"] for row in db.execute("PRAGMA table_info(users)")}
    for name in ("leaderboard_opt_in", "leaderboard_allowed"):
        if name not in columns:
            db.execute(f"ALTER TABLE users ADD COLUMN {name} INTEGER NOT NULL DEFAULT 0 CHECK({name} IN (0, 1))")


class StrictModel(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class LeaderboardChoice(StrictModel):
    leaderboard_opt_in: bool


def jump_view(metrics):
    """Side view always carries `single_leg_view` (SPEC 2); every other jump is a front-view jump."""
    return "side" if "single_leg_view" in metrics.get("warnings", ()) else "front"


def fps_class(fps):
    """The nearest standard capture rate (30, 60, 120, 240 or 480 fps) on a log scale.

    A non-positive rate has no logarithm (and never records a real jump); it falls back to the slowest
    class so a malformed stored jump cannot break the records or leaderboard calculation.
    """
    if fps <= 0:
        return FPS_CLASSES[0]
    return min(FPS_CLASSES, key=lambda rate: abs(log(fps / rate)))


def valid_jumps(db, athlete_id, since=None):
    """Jumps without a warning other than the side view's own `single_leg_view`, oldest first, each with its view
    and frame-rate class, and how many were left out because of a warning."""
    rows, excluded = [], 0
    for row in db.execute("SELECT id, created_at, metrics FROM jumps WHERE athlete_id = ? "
                          "AND (? IS NULL OR created_at >= ?) ORDER BY created_at, id", (athlete_id, since, since)):
        metrics = json.loads(row["metrics"])
        if set(metrics.get("warnings", ())) - {"single_leg_view"}:
            excluded += 1
        else:
            rows.append({**metrics, "id": row["id"], "date": row["created_at"], "view": jump_view(metrics),
                         "fps_class": fps_class(metrics["fps"])})
    return rows, excluded


def jump_margin(measure, view, value=None):
    """How much a jump must beat the record by to count: the view's smallest detectable change for the measure."""
    return SMALLEST_CHANGE[view][measure]


def jump_groups(jumps, measure):
    """{(view, frame-rate class): jumps with this measure}, so jumps are compared only within one group."""
    field = JUMP_MEASURES[measure][0]
    groups = {}
    for jump in jumps:
        if jump.get(field) is not None:
            groups.setdefault((jump["view"], jump["fps_class"]), []).append(jump)
    return groups


def progression(rows, key, margin=None):
    """The best row and the best before it (the record it beat); a tie keeps the earlier record. With `margin`, a
    new best must beat the old one by more than margin(old best value)."""
    best = previous = None
    for row in rows:
        if best is None or key(row) > (key(best) + margin(key(best)) if margin else key(best)):
            previous, best = best, row
    return best, previous


def epley(load, reps):
    return load if reps == 1 else load * (1 + reps / 30)


def compute_records(db, athlete_id, catalogue):
    recent = (datetime.now(timezone.utc) - timedelta(days=NEW_RECORD_DAYS)).date().isoformat()
    records = []

    def add(measure, unit, source, rows, value, rank=None, margin=None, **extra):
        best, previous = progression(rows, rank or value, margin)
        if best is None:
            return
        if margin:
            extra["margin"] = round(margin(value(best)), 2)

        def point(row):
            sets = {"load_kg": row["load_kg"], "reps": row["reps"]} if source == "set_log" else {}
            return {"value": value(row), "date": row["date"], "source_id": row["id"], **sets}
        records.append({"measure": measure, "unit": unit, "source": source, **extra, **point(best),
                        "previous": point(previous) if previous else None,
                        "new": previous is not None and best["date"][:10] >= recent})

    jumps, excluded = valid_jumps(db, athlete_id)
    for measure, (field, unit, _) in JUMP_MEASURES.items():
        for (view, rate), rows in sorted(jump_groups(jumps, measure).items()):
            add(measure, unit, "jump", rows, lambda row, f=field: row[f], view=view, fps_class=rate,
                margin=lambda value, m=measure, v=view: jump_margin(m, v, value))

    holds = {}
    for row in db.execute("SELECT id, created_at, metrics FROM form_sets WHERE athlete_id = ? ORDER BY created_at, id",
                          (athlete_id,)):
        metrics = json.loads(row["metrics"])
        entry = (catalogue or {}).get(metrics.get("exercise"))
        hold = (metrics.get("summary") or {}).get("hold_ms")
        if entry and entry.get("mode") == "hold" and not entry.get("experimental") and hold:
            holds.setdefault(entry["id"], []).append({"id": row["id"], "date": row["created_at"], "hold_ms": hold})
    for exercise, rows in holds.items():
        entry = catalogue[exercise]
        add("form_hold", "ms", "form_set", rows, lambda row: row["hold_ms"], exercise=exercise,
            name_bg=entry["name_bg"], name_en=entry["name_en"])

    # Field tests (SPEC 9.3): longest single-leg stance per leg, fastest sprint per distance and start (a beep start
    # includes reaction time, a line start does not) and fastest agility per test.
    tests = {}
    for row in db.execute("SELECT id, created_at, kind, data FROM measurements WHERE athlete_id = ? "
                          "AND kind IN ('balance', 'sprint', 'agility') ORDER BY created_at, id", (athlete_id,)):
        data = json.loads(row["data"])
        measure, extra = {"balance": ("balance_stance", {"leg": data.get("leg")}),
                          "sprint": ("sprint_time", {"distance_m": data.get("distance_m"), "start": data.get("start")}),
                          "agility": ("agility_time", {"test": data.get("test")})}[row["kind"]]
        value = data["stance_ms"] if row["kind"] == "balance" else data["time_ms"]
        tests.setdefault((measure, tuple(extra.items())), []).append({"id": row["id"], "date": row["created_at"],
                                                                        "value": value})
    for (measure, extra), rows in sorted(tests.items(), key=lambda item: (item[0][0], str(item[0][1]))):
        faster = measure != "balance_stance"
        add(measure, "ms", "measurement", rows, lambda row: row["value"],
            rank=(lambda row: -row["value"]) if faster else None, **dict(extra))

    # Sets with a load give the heaviest set and estimated one-rep max; sets without one (bodyweight, such as
    # pull-ups or push-ups) give the most repetitions in one set. Records are computed on every read, so editing
    # or deleting a set changes them at once.
    sets = {}
    for row in db.execute(
            "SELECT set_logs.id, day AS date, exercise_id, exercises.name, reps, load_kg FROM set_logs "
            "JOIN exercises ON exercises.id = set_logs.exercise_id WHERE athlete_id = ? "
            "ORDER BY day, set_logs.id", (athlete_id,)):
        sets.setdefault((row["name"], row["exercise_id"]), []).append(dict(row))
    for (name, exercise_id), rows in sorted(sets.items()):
        loaded = [r for r in rows if r["load_kg"]]
        add("heaviest_set", "kg", "set_log", loaded, lambda row: row["load_kg"],
            rank=lambda row: (row["load_kg"], row["reps"]), exercise_id=exercise_id, exercise=name)
        add("estimated_1rm", "kg", "set_log", [r for r in loaded if r["reps"] <= EPLEY_MAX_REPS],
            lambda row: epley(row["load_kg"], row["reps"]), exercise_id=exercise_id, exercise=name)
        add("most_reps", "reps", "set_log", [r for r in rows if not r["load_kg"]], lambda row: row["reps"],
            exercise_id=exercise_id, exercise=name)
    return {"athlete_id": athlete_id, "excluded_jumps": excluded, "records": records}


def beats_record(db, athlete_id, source, row_id, catalogue):
    """True when the new row set a record that replaced an earlier one."""
    return any(record["source"] == source and record["source_id"] == row_id and record["previous"]
               for record in compute_records(db, athlete_id, catalogue)["records"])


def training_value(db, athlete_id, measure, since):
    """Active days: distinct days with a set, workout, training session, form set or jump. Volume: kg x reps."""
    day = since[:10] if since else None
    if measure == "volume":
        return db.execute("SELECT COALESCE(SUM(reps * load_kg), 0) FROM set_logs WHERE athlete_id = ? "
                          "AND (? IS NULL OR day >= ?)", (athlete_id, day, day)).fetchone()[0]
    return db.execute(
        "SELECT COUNT(DISTINCT d) FROM (SELECT day AS d FROM set_logs WHERE athlete_id = :a "
        "UNION SELECT day FROM training_sessions WHERE athlete_id = :a "
        "UNION SELECT substr(started_at, 1, 10) FROM workouts WHERE athlete_id = :a "
        "UNION SELECT substr(created_at, 1, 10) FROM form_sets WHERE athlete_id = :a "
        "UNION SELECT substr(created_at, 1, 10) FROM jumps WHERE athlete_id = :a) WHERE :d IS NULL OR d >= :d",
        {"a": athlete_id, "d": day}).fetchone()[0]


def display_name(name):
    """First name and last initial: "Maria Ivanova" becomes "Maria I."."""
    parts = name.split()
    return parts[0] + " " + parts[-1][0] + "." if len(parts) > 1 else name.strip()


def on_leaderboard(athlete):
    """Opt-in by the athlete; under 18 also needs the coach's confirmation; consent must stand."""
    return bool(athlete["leaderboard_opt_in"] and athlete["consent_recorded"] and
                (not athlete["under_18"] or athlete["leaderboard_allowed"]))


def leaderboard_state(athlete):
    return {"leaderboard_opt_in": bool(athlete["leaderboard_opt_in"]),
            "leaderboard_allowed": bool(athlete["leaderboard_allowed"]),
            "under_18": bool(athlete["under_18"]), "shown": on_leaderboard(athlete)}


def install(app, h):
    current_user, get_db = h.current_user, h.get_db

    @app.get("/api/athletes/{athlete_id}/records")
    def athlete_records(athlete_id: SqlitePath, user=Depends(current_user), db=Depends(get_db)):
        h.athlete_access(db, user, athlete_id)
        return compute_records(db, athlete_id, h.FORM_EXERCISES)

    @app.patch("/api/me/profile")
    def set_leaderboard_choice(body: LeaderboardChoice, user=Depends(current_user), db=Depends(get_db)):
        h.require_role(user, "athlete")
        db.execute("UPDATE users SET leaderboard_opt_in = ? WHERE id = ?", (body.leaderboard_opt_in, user["id"]))
        h.audit(db, user["id"], "leaderboard_opt_in_changed", user["id"], body.model_dump())
        db.commit()
        return leaderboard_state(db.execute("SELECT * FROM users WHERE id = ?", (user["id"],)).fetchone())

    @app.get("/api/clubs/me/leaderboard")
    def leaderboard(measure: Literal["active_days", "volume", "jump_height", "flight_time"] = "jump_height",
                    period: Literal["30", "90", "all"] = "all", view: Literal["front", "side"] = "front",
                    group_id: Annotated[int | None, Query(gt=0, le=SQLITE_MAX)] = None,
                    user=Depends(current_user), db=Depends(get_db)):
        if group_id is not None and h.scoped_group(db, user, group_id)["club_id"] != user["club_id"]:
            raise HTTPException(404, "Group not found")
        since = None if period == "all" else (datetime.now(timezone.utc) - timedelta(days=int(period))).isoformat()
        jump = measure in JUMP_MEASURES
        field, unit, digits = JUMP_MEASURES[measure] if jump else (None, *TRAINING_MEASURES[measure])
        rows, not_shown = [], 0
        for athlete in db.execute(
                "SELECT * FROM users WHERE role = 'athlete' AND active = 1 AND club_id = ? AND (? IS NULL OR id IN "
                "(SELECT user_id FROM group_members WHERE group_id = ?)) ORDER BY id",
                (user["club_id"], group_id, group_id)):
            if not on_leaderboard(athlete):
                not_shown += 1
                continue
            if not jump:
                value = training_value(db, athlete["id"], measure, since)
                if value:
                    rows.append({"name": display_name(athlete["name"]), "value": round(value), "date": None,
                                 "fps_class": 0, "you": athlete["id"] == user["id"]})
                continue
            # The athlete's record under the same rule as their records page, per frame-rate class of this view.
            for (jumps_view, rate), jumps in jump_groups(valid_jumps(db, athlete["id"], since)[0], measure).items():
                if jumps_view == view:
                    best = progression(jumps, lambda jump: jump[field],
                                       lambda value: jump_margin(measure, view, value))[0]
                    rows.append({"name": display_name(athlete["name"]), "value": round(best[field], digits),
                                 "date": best["date"], "fps_class": rate, "you": athlete["id"] == user["id"]})
        # Ranked within each frame-rate class; ties share a rank.
        rows.sort(key=lambda row: (row["fps_class"], -row["value"], row["name"]))
        start = {}
        for index, row in enumerate(rows):
            first = start.setdefault(row["fps_class"], index)
            tied = index > first and row["value"] == rows[index - 1]["value"]
            row["rank"] = rows[index - 1]["rank"] if tied else index - first + 1
        result = {"measure": measure, "unit": unit, "period": period, "group_id": group_id, "view": view,
                  "smallest_change": SMALLEST_CHANGE[view][measure] if jump else None, "rows": rows}
        if user["role"] == "athlete":
            result["me"] = leaderboard_state(user)
        else:
            result["not_shown"] = not_shown
        return result

    return {"athlete_records": athlete_records, "leaderboard": leaderboard}
