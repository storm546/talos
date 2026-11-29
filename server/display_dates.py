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
