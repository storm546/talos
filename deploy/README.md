# Deploying the Talos club server

The Docker setup runs the API in one container with a SQLite file in a named volume. A reverse proxy
terminates TLS. Docker publishes the API port on `127.0.0.1:8171`. The systemd setup below runs the
same API without Docker.

```
internet --443--> nginx / Nginx Proxy Manager --http--> 127.0.0.1:8171 -> container :8000
```

## 0. Prerequisites

- A home server with Docker and the Compose plugin (`docker compose version`).
- A DNS record (A or AAAA) pointing a name such as `jumpscan.example.com` at the server's public address;
  ports 80 and 443 forwarded to the server if it sits behind NAT.
- Certificates. The examples below use Let's Encrypt.

## 1. Get the code

```sh
git clone <repository-url> /srv/jumpscan
cd /srv/jumpscan
git checkout main          # deploy reviewed code, not the working branch
```

## 2. Build and start

Set `FORWARDED_ALLOW_IPS` in the shell or a Compose `.env` file to the trusted reverse proxy's
address as seen by uvicorn. Both Docker and systemd start uvicorn with `--proxy-headers` and
`--forwarded-allow-ips` using this value. Do not use `*`: only trusted proxies may supply client addresses.
For Docker bridge networking, a proxy on the same host normally appears as the Docker bridge gateway
(inspect the network's gateway); a proxy container on a shared network appears as that container's IP.
Use a stable proxy address and set that value, rather than assuming host loopback reaches the container.
For a direct Docker run, pass `-e FORWARDED_ALLOW_IPS=<proxy address>`; Compose requires the variable too.

Set `JUMPSCAN_NANOGPT_KEY_FILE` to a readable, private file containing the NanoGPT API key to use
`deepseek/deepseek-v4.1-flash-1017` for text and `nvidia/nemotron-3.5-super-vl` for photos. Mount the file read-only
inside the container when using Compose. A configured `JUMPSCAN_LLM_URL` takes precedence and uses
`JUMPSCAN_LLM_MODEL` with its optional `JUMPSCAN_LLM_KEY_FILE`.

Configure text fallbacks with `JUMPSCAN_LLM_FALLBACK` and image-capable fallbacks with `JUMPSCAN_VISION_FALLBACK`.
Both accept comma-separated `url|model|keyfile` entries. The key file is optional for unauthenticated endpoints.
The server tries the next provider on timeouts, rate limits, exhausted credit or 5xx responses.
`JUMPSCAN_LLM_TIMEOUT` defaults to 60 seconds; one assistant chat request gives up after `JUMPSCAN_ASSISTANT_DEADLINE`
(25 seconds, under the app's 30-second wait) with a plain "unavailable" answer. Use `JUMPSCAN_VISION_MODEL` to override the photo model
and `JUMPSCAN_VISION_TIMEOUT` to override its 90-second timeout.

Example systemd drop-in for NanoGPT DeepSeek first and NVIDIA NIM as fallback (no keys in the file, only paths
to private key files):

```ini
[Service]
Environment=JUMPSCAN_LLM_URL=https://nano-gpt.com/api/v1
Environment=JUMPSCAN_LLM_MODEL=deepseek/deepseek-v4.1-flash-1017
Environment=JUMPSCAN_LLM_KEY_FILE=/etc/jumpscan/nanogpt.key
Environment=JUMPSCAN_LLM_FALLBACK=https://integrate.api.nvidia.com/v1|nvidia/nemotron-3-ultra-550b-a55b|/etc/jumpscan/nvidia.key
Environment=JUMPSCAN_VISION_MODEL=nvidia/nemotron-3.5-super-vl
Environment=JUMPSCAN_LLM_BALANCE_URL=https://nano-gpt.com/api/check-balance
Environment=JUMPSCAN_LLM_MIN_BALANCE_USD=1.00
Environment=JUMPSCAN_ASSISTANT_DAILY_LIMIT=100
```

Usage and limits: every model call records its tokens per model per day. With `JUMPSCAN_LLM_BALANCE_URL` set,
the NanoGPT balance is checked with the model's key (sent as `x-api-key`), cached for 10 minutes, and the model is
skipped for the next one while the spendable balance is below `JUMPSCAN_LLM_MIN_BALANCE_USD` (default 1.00).
402, 429 and "insufficient credit" replies also hand off. `JUMPSCAN_ASSISTANT_DAILY_LIMIT` caps assistant messages
per person per UTC day (default 100, 0 turns it off); over it the user gets a plain 429. Admins see today's usage,
the balance and the answering model at the top of the dashboard's audit log and at `GET /api/admin/ai-usage`.

Use `JUMPSCAN_OVERPASS_URL` and `JUMPSCAN_NOMINATIM_URL` to override nearby store lookup endpoints.
Add these settings under `environment:` in the Compose file or as `Environment=` lines in the systemd unit.

```sh
export FORWARDED_ALLOW_IPS=<proxy-address-as-seen-by-the-container>
docker compose up -d --build
docker compose ps
curl -i http://127.0.0.1:8171/        # expect HTTP/1.1 200 and the dashboard HTML
docker inspect --format '{{.State.Health.Status}}' jumpscan   # expect healthy
```

The database file is `/data/jumpscan.db` inside the `jumpscan-data` volume. If you ever replace the
volume with a bind mount, make sure the mounted directory is writable by the unprivileged container user
(uid/gid of `jumpscan`, created in the image).

### Without Docker (systemd)

Use this where Docker is not available (for example inside an LXC container). Python 3.13 is assumed.

```sh
useradd --system --home-dir /srv/jumpscan --shell /usr/sbin/nologin jumpscan
git clone <repository-url> /srv/jumpscan && cd /srv/jumpscan && git checkout main
python3 -m venv .venv && .venv/bin/pip install -r server/requirements.txt
cp deploy/jumpscan.service /etc/systemd/system/
# If the reverse proxy runs on another machine, set HOST in the unit to this machine's LAN address.
# Also set FORWARDED_ALLOW_IPS in the unit to that proxy's address.
systemctl daemon-reload && systemctl enable --now jumpscan
curl -i http://127.0.0.1:8171/        # expect HTTP/1.1 200
```

The database is `/var/lib/jumpscan/jumpscan.db` (systemd creates the directory for the service user).
When the proxy is on the same host and connects over loopback, use `FORWARDED_ALLOW_IPS=127.0.0.1`
(the unit's default). This also applies to Docker with host networking when the proxy connects via
`127.0.0.1`; the supplied Compose deployment uses bridge networking instead.
For the commands below, replace `docker compose exec jumpscan python` with
`sudo -u jumpscan env JUMPSCAN_DB=/var/lib/jumpscan/jumpscan.db /srv/jumpscan/.venv/bin/python`, run from
`/srv/jumpscan`. Undo: `systemctl disable --now jumpscan`, remove the unit file, `/srv/jumpscan`,
`/var/lib/jumpscan` and the `jumpscan` user.

## 3. Create the first admin

Users are created through the API by an admin, so the first one has to be inserted once. Either use the
seed below (it creates `admin@demo.test`) or insert your own admin with this snippet, run on the host:

```sh
read -rsp "new admin password: " JSPW; echo
docker compose exec -T -e JSPW="$JSPW" jumpscan python - <<'PY'
import os, secrets
from server.main import database, database_path, password_hash

email = "admin@club.example"          # change this
password = os.environ["JSPW"]
salt = secrets.token_bytes(16)
with database(database_path()) as db:
    db.execute("INSERT OR IGNORE INTO clubs(name) VALUES ('Main Club')")
    club_id = db.execute("SELECT id FROM clubs WHERE name = 'Main Club'").fetchone()[0]
    db.execute(
        "INSERT INTO users(club_id, name, email, role, password_salt, password_hash)"
        " VALUES (?, ?, ?, 'admin', ?, ?)",
        (club_id, "Club Admin", email, salt, password_hash(password, salt)),
    )
    db.commit()
print("admin created:", email)
PY
unset JSPW
```

The password is passed as an environment variable, not as an argument, so it does not land in your shell
history. Then log in on the dashboard with that email and password.

Login is limited per email and client-address pair (5 failures per 15 minutes) and per client address
across all emails (30 failures per 15 minutes). Behind a reverse proxy the address is taken from the proxy's `X-Forwarded-For` header, so
configure `FORWARDED_ALLOW_IPS` as described above. Uvicorn accepts forwarded headers only from the
listed proxy addresses; untrusted clients cannot set their own rate-limit address through that header.

Role model for the rest: an admin creates coaches and athletes (`POST /api/users`), a coach creates
athletes in their own club. An admin, or a coach for athletes of their own club, sets a new password with
`POST /api/users/{id}/password` (also on the dashboard's Users page); this signs that user out everywhere.

## 4. Seed demo accounts

Synthetic data only — no real athlete is involved:

```sh
docker compose exec -T jumpscan python -m server.seed --reset-demo
```

Creates club "Демо клуб" with `admin@demo.test`, `coach@demo.test` and six athletes
(`athlete1@demo.test`, `athlete2@demo.test`, `athlete4@demo.test` to `athlete7@demo.test`), and
"Втори демо клуб" with `coach2@demo.test`, `athlete3@demo.test`. Password for all of them: `demo1234`.
The reset replaces records for the exact demo accounts above, not all accounts in either club or at
`@demo.test`. It restores their passwords, consent and sample data, and signs out existing demo
sessions. It preserves non-demo accounts and their data, shared sessions or plans used by non-demo
accounts, and the audit log. Plain `python -m server.seed` is the non-destructive initial seed.

For a shared demo, schedule the nightly reset outside active testing hours. Run the Compose command from
the checkout directory. For a systemd deployment, run `python -m server.seed --reset-demo` from the
checkout with the service's virtual environment,
user and `JUMPSCAN_DB` setting. Do not install it on a real club's database. The reset regenerates
recent jumps, technique sets and food logs, today's wellbeing check-ins, a test from one week ago
with a report, and an upcoming test. Warn testers that their demo changes are removed each night.

Treat these as public demo credentials. Create accounts with unique passwords for real clubs.

## 5. Reverse proxy with HTTPS

### Plain nginx

Install nginx and certbot, then:

```nginx
# /etc/nginx/sites-available/jumpscan
server {
    listen 80;
    server_name jumpscan.example.com;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    http2 on;
    server_name jumpscan.example.com;

    ssl_certificate     /etc/letsencrypt/live/jumpscan.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/jumpscan.example.com/privkey.pem;

    client_max_body_size 3m;           # accommodates base64-encoded meal and pantry photos
    add_header Strict-Transport-Security "max-age=31536000" always;   # browsers stay on HTTPS

    location = /api/events {
        proxy_pass http://127.0.0.1:8171;
        proxy_buffering off;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    location / {
        proxy_pass http://127.0.0.1:8171;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

```sh
ln -s /etc/nginx/sites-available/jumpscan /etc/nginx/sites-enabled/jumpscan
nginx -t && systemctl reload nginx
certbot --nginx -d jumpscan.example.com --redirect
```

Point the app at `https://jumpscan.example.com`. Release builds of the app only accept `https://`.

### Nginx Proxy Manager

1. Proxy Hosts -> Add Proxy Host.
2. Domain Names: `jumpscan.example.com`; Scheme `http`.
3. Forward Hostname/IP and Forward Port: if NPM shares a Docker network with JumpScan, use `jumpscan`
   and port `8000`. If NPM runs with host networking, use `127.0.0.1` and port `8171` (the port compose
   publishes). The container itself always listens on `8000`.
4. Enable "Block Common Exploits".
5. SSL tab: request a new Let's Encrypt certificate, enable Force SSL, HTTP/2 and HSTS.
6. If serving meal and pantry photos, set `client_max_body_size 3m;` in the proxy host's Advanced settings.

NPM running in a normal container cannot reach the host's `127.0.0.1:8171`; use a shared Docker network
(`docker network connect`) and proxy to `jumpscan:8000`, or run NPM with host networking.

## 6. Backups

The club database contains private athlete data. From the Compose project directory, create a private
backup directory and stream a consistent SQLite snapshot out of the running service. The command
prints the backup location only after the snapshot and checksum are complete.

```sh
(
    set -eu
    umask 077
    archive=$(mktemp -d "./talos-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
    docker compose exec -T jumpscan python -m server.db_snapshot backup > "$archive/club.db.partial"
    mv "$archive/club.db.partial" "$archive/club.db"
    (cd "$archive" && sha256sum club.db > SHA256SUMS)
    echo "$archive"
)
```

Store the completed directory off the server. Allow space for a database-sized temporary file inside
the container and for the archive on the host. A failed backup can leave an incomplete directory.

To restore, select the saved directory and verify its checksum. Stop the service and run the restore
in a one-off container with the same data volume and service user. The restore validates the snapshot
before writing. The last command starts the service only after the restore succeeds.

```sh
(
    set -eu
    archive=./talos-REPLACE-WITH-YOUR-BACKUP
    (cd "$archive" && sha256sum -c SHA256SUMS)
    docker compose stop jumpscan
    docker compose run --rm --no-deps -T jumpscan python -m server.db_snapshot restore < "$archive/club.db"
    docker compose start jumpscan
)
```

After startup, sign in and check a known club record. If restoration fails after the stop,
inspect the error and select a verified backup before starting the service.

## 7. Undo

```sh
cd /srv/jumpscan
docker compose down            # stop and remove the container, keep the data volume
# docker compose down -v       # also delete the volume: all users and jumps are gone
```

Then remove what the proxy added: delete the Proxy Host in NPM or the
`/etc/nginx/sites-available/jumpscan` symlink and reload nginx, remove the certificate
(`certbot delete --cert-name jumpscan.example.com`), and remove the DNS record. Deleting the cloned
directory finishes the job — nothing else on the host was touched.

## Notes and limits

- Single uvicorn process, no workers: fine for a club, and it keeps SQLite writes simple.
- The API is HTTP inside the host. Do not expose `8171` on a public interface; the compose file binds it
  to `127.0.0.1` on purpose.
- Login is rate limited to 5 failures per email and address pair and 30 failures per address per 15 minutes;
  default request bodies are capped at 16 KiB. Form uploads allow 64 KiB. Meal and pantry photo routes accept
  base64-encoded JPEGs up to 2 MiB before encoding. The address limit needs `--proxy-headers --forwarded-allow-ips`
  (set in both startup paths using `FORWARDED_ALLOW_IPS`) to see through the reverse proxy.
- Each process admits up to four simultaneous login hashes. Complete downloads, check-in lists and team
  check-ins, session reports, training and nutrition calculations, nutrition target/program writes,
  and assistant chat and confirmation share two slots.
  Busy requests receive `503` and `Retry-After: 2`; busy login attempts are still audited. These limits
  are independent of the existing login and assistant rate limits. Reserve disk space for complete
  downloads in the service's temporary directory as well as for the database.
- Audit entries have no automatic expiry. Keep them in the database and include the database in the
  usual backups. Monitor database and backup storage. If you change audit retention, verify the archive
  and decide how administrators will access archived entries.
- For jump and technique analysis, the app sends measurements. For meal and pantry photo analysis,
  the app sends a JPEG to the API,
  which forwards it to the configured vision model. The API does not store photos in its database,
  application files, logs or audit records.
