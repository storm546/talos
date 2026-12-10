"""Owner CLI for one-use Talos iOS Beta invitations.

    python -m server.beta_invites --db PATH --base-url https://talos.example --count 2 > invites.txt

Each invite is a random token printed once as `BASE/beta/join#TOKEN`. The fragment never reaches a server or proxy
log. Only the SHA-256 of the token is stored. Stdout carries the links and nothing else; the audit row records the
count and expiry, never the token.
"""

import argparse
import secrets
import sys
import time
from urllib.parse import urlsplit

from . import main, programs_api

CLUB_NAME = "Talos iOS Beta"
EXPIRES_DAYS = 14
MAX_COUNT = 20


def base_url(value):
    parts = urlsplit(value)
    if parts.scheme != "https" or not parts.hostname or parts.query or parts.fragment or parts.path not in ("", "/"):
        raise argparse.ArgumentTypeError("base URL must be an https origin, for example https://talos.example")
    return f"https://{parts.netloc}"


def count(value):
    number = int(value)
    if not 1 <= number <= MAX_COUNT:
        raise argparse.ArgumentTypeError(f"count must be between 1 and {MAX_COUNT}")
    return number


def club_id(db):
    row = db.execute("SELECT id FROM clubs WHERE name = ?", (CLUB_NAME,)).fetchone()
    if row is None:
        cursor = db.execute("INSERT INTO clubs(name) VALUES (?)", (CLUB_NAME,))
        row = {"id": cursor.lastrowid}
    programs_api.add_library(db, row["id"])
    return row["id"]


def issue(db_path, origin, number):
    main.init_db(db_path)
    expires_at = time.time() + EXPIRES_DAYS * 86400
    links = []
    with main.database(db_path) as db:
        target = club_id(db)
        for _ in range(number):
            token = secrets.token_urlsafe(32)
            db.execute("INSERT INTO beta_invites(token_hash, club_id, expires_at) VALUES (?, ?, ?)",
                       (main.token_hash(token), target, expires_at))
            links.append(f"{origin}/beta/join#{token}")
        main.audit(db, None, "beta_invites_issued", target, {"count": number, "expires_at": expires_at})
    return links


def parse(argv):
    parser = argparse.ArgumentParser(description="Issue one-use Talos iOS Beta invite links to stdout.")
    parser.add_argument("--db", required=True, help="path to the SQLite database")
    parser.add_argument("--base-url", required=True, type=base_url, help="public https origin of the site")
    parser.add_argument("--count", type=count, default=1, help=f"number of invites, 1 to {MAX_COUNT}")
    return parser.parse_args(argv)


def main_cli(argv=None):
    args = parse(argv)
    for link in issue(args.db, args.base_url, args.count):
        print(link)
    return 0


if __name__ == "__main__":
    sys.exit(main_cli())
