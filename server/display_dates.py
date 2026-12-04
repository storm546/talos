from datetime import datetime, timezone
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

try:
    SOFIA = ZoneInfo("Europe/Sofia")
except ZoneInfoNotFoundError:  # no time-zone data on the host: fall back to UTC rather than fail at startup
    SOFIA = timezone.utc


def local_today():
    """Today's date where the clubs are (Europe/Sofia), not UTC: 00:00-02:00 local is still yesterday in UTC."""
    return datetime.now(SOFIA).date()


BG_MONTHS = (
    "януари", "февруари", "март", "април", "май", "юни",
    "юли", "август", "септември", "октомври", "ноември", "декември",
)
EN_MONTHS = (
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
)


def display_date(day, language):
    months = BG_MONTHS if language == "bg" else EN_MONTHS
    return f"{day.day} {months[day.month - 1]}"


def display_date_range(first, last, language):
    start = str(first.day) if first.month == last.month else display_date(first, language)
    return f"{start}–{display_date(last, language)}"
