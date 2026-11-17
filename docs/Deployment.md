# UddharNow deployment guide

Three ways to run the system, from simplest to public:

| Setup | Use it for | Needs |
| --- | --- | --- |
| A. Laptop, plain Python | Defense day (most reliable), development | Python venv, built web app |
| B. Laptop, Docker | Defense day with one command | Docker Desktop running |
| C. VPS, Docker + HTTPS | Public demo, final term | Ubuntu VPS, a domain name |

Phones always reach the laptop or VPS over the network; nothing runs in the cloud.

---

## A. Laptop, plain Python (recommended for the defense)

1. Build the web app once (after any app change):
   ```bash
   cd app
   G:\SDKs\flutter\bin\flutter build web --release
   ```
2. Start the API (terminal 1):
   ```bash
   cd backend
   .venv\Scripts\python main.py --api
   ```
3. Serve the web app (terminal 2):
   ```bash
   backend\.venv\Scripts\python -m http.server 5000 --directory app\build\web
   ```
4. Turn on the laptop's mobile hotspot (Windows Settings > Network > Mobile hotspot) and connect the phones to it.
5. Find the laptop's address on the hotspot: `ipconfig` -> the IPv4 address of the hotspot adapter, usually `192.168.137.1`.
6. On each phone open `http://<laptop-ip>:5000`. The web app finds the API on port 8000 of the same address by itself.
   The Android app instead needs the address in Settings: `http://<laptop-ip>:8000`.
7. The first time, Windows asks whether Python may accept connections: allow **Private networks**.

Check from a phone: `http://<laptop-ip>:8000/api/v1/health` should show `"status": "ok"` and `"road_graph": true`.

## B. Laptop, Docker

1. Start Docker Desktop and wait until it says *Engine running*.
2. Build the web app (step A1) and make sure `backend/data/graph/dhaka_drive.json.gz` exists.
3. From the repository root:
   ```bash
   docker compose -f deploy/docker-compose.yml up --build
   ```
4. Phones open `http://<laptop-ip>` (port 80). Caddy serves the app and forwards `/api`, `/ws` and `/media` to the API, so no address needs typing.

Data lives in the `uddharnow_uddhar-data` Docker volume and survives restarts.
Reset to the seed data: `docker compose -f deploy/docker-compose.yml down -v`.

## C. VPS with HTTPS

Tested layout: Ubuntu 24.04, 2 vCPU, 2 GB RAM is plenty for the midterm.

1. **DNS:** point an A record (e.g. `uddharnow.example.com`) to the VPS IP.
2. **Firewall:**
   ```bash
   sudo ufw allow OpenSSH && sudo ufw allow 80 && sudo ufw allow 443 && sudo ufw enable
   ```
3. **Docker:** install Docker Engine and the compose plugin from docs.docker.com for Ubuntu.
4. **Code:** `git clone <repo> /opt/uddharnow` (or copy it with `scp`).
5. **Files not in Git** - copy from the laptop:
   ```bash
   scp backend/data/graph/dhaka_drive.json.gz user@vps:/opt/uddharnow/backend/data/graph/
   scp -r app/build/web user@vps:/opt/uddharnow/app/build/
   ```
6. **Domain:** `cp deploy/.env.example deploy/.env` and set `UDDHARNOW_DOMAIN=uddharnow.example.com`.
7. **Start:**
   ```bash
   cd /opt/uddharnow
   docker compose -f deploy/docker-compose.yml up -d --build
   ```
   Caddy gets a Let's Encrypt certificate on the first request. Open `https://uddharnow.example.com`.
8. **Nightly backup** (keeps the last 7), `crontab -e`:
   ```
   0 2 * * * cd /opt/uddharnow && docker compose -f deploy/docker-compose.yml exec -T api python main.py --backup
   ```
9. **Update after a code change:** `git pull`, copy a new web build if the app changed, then
   `docker compose -f deploy/docker-compose.yml up -d --build`.

Before going public, set `UDDHARNOW_CORS_ORIGINS` in `docker-compose.yml` to your domain instead of `*`.

---

## Android app

1. Install Android Studio (or the command-line tools) and run `G:\SDKs\flutter\bin\flutter doctor --android-licenses` to read and accept the licences.
2. Build: `cd app` then `G:\SDKs\flutter\bin\flutter build apk --release`.
3. Install `app\build\app\outputs\flutter-apk\app-release.apk` on the phone.
4. In the app: gear icon > Server address > `http://<laptop-ip>:8000` (or `https://<domain>` on the VPS) > Save and test.

The app allows plain `http` so it can talk to the laptop on the hotspot.

## Rebuilding the Dhaka road graph

Needed only on a new machine or to refresh OpenStreetMap data (about 4 minutes, needs internet):
```bash
cd backend
.venv-tools\Scripts\python tools\extract_dhaka_graph.py
```

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| App says "Cannot reach the server" | Check the address in Settings; open `/api/v1/health` from the phone's browser; allow Python through the Windows firewall |
| "Live" dot stays grey | Same as above for port 8000; on the VPS check that Caddy forwards `/ws/*` |
| Map background is blank | Map tiles come from OpenStreetMap and need internet; give the hotspot mobile data |
| Safe route returns 503 | The road graph file is missing from `data/graph/` |
| A phone or browser still shows the old app after an update | Browsers cache the web build: hard-refresh (Ctrl+Shift+R) or clear the site data on the phone |
| Want the clean demo data back | Console: Data tools > Reload seed data. Docker: `down -v` then `up` |
| Docker: "failed to connect to the docker API" | Docker Desktop is not running yet; start it and wait for *Engine running* |
