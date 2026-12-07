"""Today: one scoped aggregate for the phone's home screen and the athlete's dashboard page (SPEC 10.2).

Every section calls the same route functions the app uses one by one, as the caller, so its scope and its numbers
are always the ones those routes return. A section that fails or has nothing to show is null; the others still
return. No tables of its own.
"""

from datetime import date, datetime, timedelta, timezone
import json
import logging
from typing import Annotated, Literal

from fastapi import Depends, HTTPException, Query

from . import assistant_api, insights, week_api
from .readiness_api import wellbeing_sum

MAX_PLAN_ITEMS, MAX_SESSIONS, MAX_RECORDS = 20, 10, 10


def route(app, path):
    """The endpoint function of a GET route, called directly with explicit arguments."""
    return next(r.endpoint for r in app.router.routes if getattr(r, "path", None) == path and "GET" in r.methods)


def readiness(c):
    days = c.get("/api/athletes/{athlete_id}/readiness")(athlete_id=c.uid, days=1, day=c.day, user=c.user, db=c.db)
    today = days["days"][0]
    return {"status": today["status"], "still_learning": today["status"] == "still_learning",
            "checked_in": today["checked_in"], "factors": today["factors"], "note": days["note"]}


def checkin(c):
    row = c.db.execute("SELECT * FROM checkins WHERE athlete_id = ? AND day = ?", (c.uid, c.day)).fetchone()
    return {"done": row is not None, "wellbeing": None if row is None else wellbeing_sum(dict(row)), "out_of": 25}


def plan(c):
    weekday, items = c.date.weekday(), []
    for p in c.get("/api/plans")(club_id=None, user=c.user, db=c.db):
        start = date.fromisoformat(p["starts_on"])
        if not start <= c.date < start + timedelta(weeks=p["weeks"]):
            continue
        items += [{"plan_id": p["id"], "plan": p["title"], "exercise": i["exercise"], "sets": i["sets"],
                   "reps": i["reps"], "reps_max": i["reps_max"], "load_kg": i["load_kg"]}
                  for i in p["items"] if i["weekday"] == weekday]
    workouts = c.get("/api/workouts")(athlete_id=None, from_=c.day, to=c.day, limit=1, offset=0, user=c.user, db=c.db)
    sets = c.db.execute("SELECT COUNT(*) FROM set_logs WHERE athlete_id = ? AND day = ?", (c.uid, c.day)).fetchone()[0]
    mode = (week_api.adjustment(c.db, c.uid, c.day) or {}).get("mode")  # "not feeling 100%" (SPEC 10.3)
    items = [] if mode == "rest" else [week_api.lighter(i) for i in items] if mode == "lighter" else items
    return {"items": items[:MAX_PLAN_ITEMS], "more": max(len(items) - MAX_PLAN_ITEMS, 0),
            "logged": bool(workouts) or sets > 0, "adjusted": mode}


def training(c):
    sessions = c.get("/api/training-sessions")(athlete_id=None, from_=c.day, to=c.day, user=c.user, db=c.db)
    load = c.get("/api/athletes/{athlete_id}/load")(athlete_id=c.uid, days=7, day=c.day, user=c.user, db=c.db)
    ratio = load["acute_chronic"]
    first = (c.date - timedelta(days=6)).isoformat()
    by_day = dict(c.db.execute("SELECT day, SUM(minutes * rpe) FROM training_sessions WHERE athlete_id = ? AND day BETWEEN ? AND ? "
                               "GROUP BY day", (c.uid, first, c.day)).fetchall())
    return {"sessions": [{k: s[k] for k in ("id", "kind", "minutes", "rpe", "load", "source")}
                         for s in sessions[:MAX_SESSIONS]],
            "daily": [by_day.get((c.date - timedelta(days=6 - n)).isoformat(), 0) for n in range(7)],
            "total_load": by_day.get(c.day, 0),
            "acute_load": load["acute_load"], "chronic_load": load["chronic_load"],
            "acute_chronic": {**ratio, "still_learning": not ratio["ready"]}}


def nutrition(c):
    summary = c.get("/api/athletes/{athlete_id}/nutrition/summary")(athlete_id=c.uid, day=c.day, user=c.user, db=c.db)
    keys = ("kcal", "protein_g", "carbs_g", "fat_g")
    logs = c.db.execute("SELECT COUNT(*) FROM food_logs WHERE athlete_id = ? AND day = ?", (c.uid, c.day)).fetchone()[0]
    return {"eaten": {k: summary["totals"][k] for k in keys}, "target": summary["target"], "logs": logs}


def weight(c):
    series = c.get("/api/athletes/{athlete_id}/weights")(athlete_id=c.uid, from_=None, to=c.day, user=c.user, db=c.db)
    if not series["weights"]:
        return None
    latest = series["weights"][-1]
    trend = series["trend"][-1] if series["trend"] else None
    since = (c.date - timedelta(days=27)).isoformat()
    return {"day": latest["day"], "kg": latest["kg"], "trend_kg": trend and trend["trend_kg"],
            "trend_day": trend and trend["day"],
            "series": [round(t["trend_kg"], 2) for t in series["trend"] if t["day"] >= since]}


def records(c):
    found = c.get("/api/athletes/{athlete_id}/records")(athlete_id=c.uid, user=c.user, db=c.db)["records"]
    since = (c.date - timedelta(days=6)).isoformat()
    recent = sorted((r for r in found if r["new"] and since <= r["date"][:10] <= c.day),
                    key=lambda r: r["date"], reverse=True)
    return [{k: r.get(k) for k in ("measure", "value", "unit", "date", "reps", "exercise", "name_bg", "name_en", "previous")}
            for r in recent[:MAX_RECORDS]]


def next_session(c):
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    sessions = c.get("/api/sessions")(from_=now, to=None, limit=20, offset=0, user=c.user, db=c.db)
    upcoming = next((s for s in sessions if not s["cancelled"]), None)
    return upcoming and {k: upcoming[k] for k in ("id", "title", "starts_at", "place", "test")}


def body(c):
    """The latest Navy body-fat estimate and the first one, for the Today tile (SPEC 10.9)."""
    rows = [json.loads(r[1]) | {"day": r[0][:10]} for r in c.db.execute(
        "SELECT created_at, data FROM measurements WHERE athlete_id = ? AND kind = 'body' ORDER BY created_at DESC "
        "LIMIT 60", (c.uid,))]
    estimates = [r for r in rows if r.get("body_fat_pct") is not None]
    if not estimates:
        return None
    latest, first = estimates[0], estimates[-1]
    return {"day": latest["day"], "pct": latest["body_fat_pct"], "error_pct": latest["body_fat_error_pct"],
            "series": [r["body_fat_pct"] for r in reversed(estimates[:12])],
            "first_day": first["day"], "first_pct": first["body_fat_pct"]}


def form(c):
    """The latest camera technique set, for the Today tile."""
    sets = c.get("/api/form")(athlete_id=None, limit=1, offset=0, user=c.user, db=c.db)
    if not sets:
        return None
    s, summary = sets[0], sets[0].get("summary") or {}
    return {"exercise": s.get("exercise"), "day": s["created_at"][:10], "reps": summary.get("repetition_count"),
            "partial": summary.get("partial_count"), "hold_ms": summary.get("hold_ms"),
            "notes": len(s.get("warnings") or [])}


def figure(c):
    """Direct and assisting set counts per catalogue muscle in the last seven days."""
    row = c.db.execute("SELECT json_extract(data, '$.sex') FROM measurements WHERE athlete_id = ? AND kind = 'body' "
                       "AND json_extract(data, '$.sex') IS NOT NULL ORDER BY created_at DESC LIMIT 1", (c.uid,)).fetchone()
    first = (c.date - timedelta(days=6)).isoformat()
    sets = c.db.execute("""
        WITH sets AS (
            SELECT s.id, e.muscles_primary, e.muscles_secondary
            FROM set_logs s JOIN exercises e ON e.id = s.exercise_id
            WHERE s.athlete_id = ? AND s.day BETWEEN ? AND ?
        ), credits AS (
            SELECT sets.id, m.value AS muscle, 1 AS direct FROM sets, json_each(muscles_primary) m
            UNION ALL
            SELECT sets.id, m.value AS muscle, 0 AS direct FROM sets, json_each(muscles_secondary) m
        ), unique_credits AS (
            SELECT id, muscle, MAX(direct) AS direct FROM credits GROUP BY id, muscle
        )
        SELECT muscle, SUM(direct), SUM(1 - direct) FROM unique_credits GROUP BY muscle
    """, (c.uid, first, c.day))
    direct, assisting = {}, {}
    for muscle, primary, secondary in sets:
        if primary:
            direct[muscle] = primary
        if secondary:
            assisting[muscle] = secondary
    # The exercises behind each muscle, most sets first, at most five, for the figure's muscle sheet.
    trained = c.db.execute("""
        SELECT m.value, e.name, e.name_en, COUNT(DISTINCT s.id) AS n
        FROM set_logs s JOIN exercises e ON e.id = s.exercise_id
        JOIN (SELECT x.id, j.value FROM exercises x, json_each(x.muscles_primary) j
              UNION SELECT x.id, j.value FROM exercises x, json_each(x.muscles_secondary) j) m ON m.id = e.id
        WHERE s.athlete_id = ? AND s.day BETWEEN ? AND ?
        GROUP BY m.value, e.id ORDER BY m.value, n DESC, e.name
    """, (c.uid, first, c.day))
    exercises = {}
    for muscle, name, name_en, _ in trained:
        if len(exercises.setdefault(muscle, [])) < 5:
            exercises[muscle].append({"name": name, "name_en": name_en})
    return {"sex": row and row[0], "sets": direct, "assisting_sets": assisting, "exercises": exercises}


def adjustment(c):
    return week_api.adjustment(c.db, c.uid, c.day)


def week(c):
    return {"week": f"{c.date.isocalendar()[0]}-W{c.date.isocalendar()[1]:02d}",
            "consistency": week_api.consistency(c, c.date)}


def unread(c):
    return c.get("/api/me/unread")(user=c.user, db=c.db)["comments"]


SECTIONS = {"readiness": readiness, "checkin": checkin, "plan": plan, "training": training, "nutrition": nutrition,
            "weight": weight, "records": records, "next_session": next_session, "unread": unread,
            "adjustment": adjustment, "week": week, "body": body, "form": form, "figure": figure}
EVERYONE = {"next_session"}  # the rest is the athlete's own data; staff get null


class Context:
    def __init__(self, app, user, db, day):
        self.app, self.user, self.db, self.uid = app, user, db, user["id"]
        self.date, self.day = day, day.isoformat()

    def get(self, path):
        return route(self.app, path)


def assistant_api_ready():
    """A model is configured; without one, Today does not start background briefing work."""
    try:
        assistant_api.model_chain()
        return True
    except HTTPException:
        return False


def install(app, h):
    app.state.briefings = insights.Briefings()

    def collect(day, language, user, db, *, wait):
        server_today = datetime.now(timezone.utc).date()
        try:
            chosen = date.fromisoformat(day) if day else server_today
        except ValueError:
            raise HTTPException(422, "day must be YYYY-MM-DD") from None
        if abs((chosen - server_today).days) > 1:
            raise HTTPException(422, "day must be within one day of the server's date (UTC)")
        # Capture the generation before reading facts, including when another server worker handles the erase.
        revision = assistant_api.deletion_id(db, user["id"]) if user["role"] == "athlete" else None
        context = Context(app, user, db, chosen)
        result = {"day": chosen.isoformat(), "role": user["role"], "language": language}
        for name, section in SECTIONS.items():
            if user["role"] != "athlete" and name not in EVERYONE:
                result[name] = None
                continue
            try:
                result[name] = section(context)
            except Exception:  # one broken or forbidden section must not hide the others (SPEC 10.2)
                logging.exception("Today section failed: %s", name)
                result[name] = None
        result["findings"] = insights.findings(context, result, language) if user["role"] == "athlete" else []
        summary = (None, None, False)
        if result["findings"] and assistant_api_ready():
            summary = app.state.briefings.get(user, result, language, revision, wait=wait)
            if wait and revision != assistant_api.deletion_id(db, user["id"]):
                raise HTTPException(409, "Data was erased while preparing this briefing. Refresh to see the new one.")
        return result, summary

    @app.get("/api/me/today")
    def today(day: Annotated[str | None, Query(max_length=10)] = None, language: Literal["bg", "en"] = "bg",
              user=Depends(h.current_user), db=Depends(h.get_db)):
        result, _ = collect(day, language, user, db, wait=False)
        return result

    @app.get("/api/me/briefing")
    def briefing(day: Annotated[str | None, Query(max_length=10)] = None, language: Literal["bg", "en"] = "bg",
                 user=Depends(h.current_user), db=Depends(h.get_db)):
        """Today's findings phrased by the language model (SPEC 10.9); text is null when there is no model."""
        result, (text, phrased_by, stale) = collect(day, language, user, db, wait=True)
        return {"day": result["day"], "text": text, "phrased_by": phrased_by, "stale": stale, "findings": result["findings"]}

    def today_findings(language="bg", user=None, db=None):
        """The assistant's read of the same findings (SPEC 10.9)."""
        result = today(day=None, language=language, user=user, db=db)
        return {"day": result["day"], "findings": result["findings"]}

    return {"today_findings": today_findings}
