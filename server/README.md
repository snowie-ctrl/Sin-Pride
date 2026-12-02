# Pride server pieces

Deployed to plutus beside the other blueprints, in `/database/API/util/` (`util` is a package, so the modules import
each other as `from . import ...`). The admin routes (`/api/pride-admin/`) are LAN only, with their own token; the
app's routes (`/api/pride/`) are public through Pride's tunnel hostname, and every request except `ping`, `auth` and
`device/identify` needs a session (`prideSession.py`). Session tokens are stored as SHA-256, every connection runs
`SET time_zone = '+00:00'`, and the app sends no `X-Device-Fingerprint` header (the fingerprint goes only to sign-in).

| File | Goes to |
|---|---|
| `prideAdminRoutes.py`, `prideRoutes.py`, `prideUserRoutes.py`, `prideLogRoutes.py` | `/database/API/util/` |
| `prideSession.py`, `prideCatalog.py`, `prideChecks.py`, `prideRules.py`, `prideHistory.py`, `prideStarters.py` | `/database/API/util/` |
| `starters/*.json` | `/database/API/util/starters/` (`prideStarters.py` looks for a `starters` folder beside itself) |
| `prideAdminConfig.json` (from `prideAdminConfig.example.json`; never committed) | `/database/API/util/`, `chmod 600` |
| `prideSmoke.py`, `prideFillEquipment.py` | `/database/API/util/` (smoke: only for the smoke test; harmless if left) |
| `schema.sql` | run once by the owner, into the scratch database and then `prideDB` |
| `liveCheck.py` | never deployed; run from the PC |

Every module the blueprints import must be there, `prideHistory.py` and `prideChecks.py` included: a missing one
makes the `try:` block in `Caduceus.py` print "pride routes not loaded" and none of the routes appear.

## Tests

    server\.venv\Scripts\python.exe -m pytest server tools -q --ignore=tools/test_makeIcon.py
    py -3.12 -m pytest tools/test_makeIcon.py -q
    importer\.venv\Scripts\python.exe -m pytest importer -q
    server\.venv\Scripts\python.exe -m pytest app/tests/stub -q
    powershell -File tools/check-public.ps1      (must print clean)

## The smoke test

`prideSmoke.py` runs 23 steps against a real MySQL scratch database: timezone, seed, signup, tokens, catalog,
program, today, log, crown, list, edit, records, accept, delete, hidden, own, ramp, rampStep, setDays, todayDays,
dayGone, stranger, signout.

    cd /database/API && /database/venv/bin/python -m util.prideSmoke --database pride_smoke

The scratch name must contain `smoke`; the tool refuses every other name, `prideDB` included. Every line should
start with `PASS`; a `FAIL` names the step. A scratch database that already holds rows fails at `seed` with "drop and
recreate it", so drop it after every run, pass or fail, and start the next from CREATE.

## The live check

`liveCheck.py` calls every route the app calls, against the real server, from the PC, as an account whose username
starts with `claude-check` (`--any-username` lifts that, for the stub tests only). The password comes from
`PRIDE_CHECK_PASSWORD`, and with `--sign-up` the login key from `PRIDE_CHECK_KEY`.

    server\.venv\Scripts\python.exe server\liveCheck.py --base <LAN base> --username claude-check --sign-up
    server\.venv\Scripts\python.exe server\liveCheck.py --base <public base> --username claude-check --outside

A base ends in `/api/pride`. After a run that signed up, rerun without `--sign-up` (signing up again answers 409
`username_taken`). `--min-exercises` (default 800, the real catalog's size) is the fewest catalog exercises it accepts; only the stub's small fixture lowers it. `--outside` also checks that nothing else answers on that host. It deletes every workout and program
the account holds before signing out, and stops at the first FAIL.

## The rollout

Each step waits for the owner's go-ahead at the time. "Claude" steps run from the PC over SSH; "owner" steps are
typed by the owner on plutus.

1. **Check what is there (Claude, read only).** `DBUtils.py` maps `"pride"` to `prideDB`, the way it maps the
   other apps' names (if not, the owner adds it), and how it hands out connections, and which MySQL user and host it connects as (step 3's GRANT must name that user
   and that host). The venv's Python version: `/database/venv/bin/python -V` (the server code needs 3.9+). `Caduceus.py` registers blueprints in `try:` blocks
   and sets no `MAX_CONTENT_LENGTH` that would refuse a 5000-exercise import (about 3 MB). The nginx site file's
   `listen` and upstream. No `util/pride*` files yet.
2. **Copy the files (Claude).** From the reviewed branch, make a tar of the server files, unpack it on plutus, copy
   into `util/` and compile each:

       git -c core.autocrlf=false archive -o pride-m4.tar HEAD:server prideAdminRoutes.py prideRoutes.py prideUserRoutes.py prideLogRoutes.py prideSession.py prideCatalog.py prideChecks.py prideRules.py prideHistory.py prideStarters.py prideSmoke.py starters schema.sql prideAdminConfig.example.json
       mkdir -p /tmp/pride-m4 && tar -xf pride-m4.tar -C /tmp/pride-m4

   (`core.autocrlf=false` keeps the LF endings.) Send the tar to plutus with `scp pride-m4.tar <you>@plutus:/tmp/`, then
   unpack it there (the `tar -xf` line, run on plutus). Copy the `.py` files and `starters/` into `/database/API/util/`,
   then `/database/venv/bin/python -m py_compile` each `.py`.
3. **Databases (owner).** `sudo mysql -e "CREATE DATABASE prideDB CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci"`
   and `sudo mysql -e "GRANT ALL ON prideDB.* TO '<the API user>'@'<that host>'"`; the same for `pride_smoke`; then
   `sudo mysql pride_smoke < /tmp/pride-m4/schema.sql`.
4. **Smoke test (Claude).** `cd /database/API && /database/venv/bin/python -m util.prideSmoke --database pride_smoke`,
   every line PASS (23 steps). Then (owner) `sudo mysql -e "DROP DATABASE pride_smoke"`, pass or fail. A FAIL is
   fixed on the branch, reviewed, recopied, and the scratch database made again.
5. **Load the schema (owner).** `sudo mysql prideDB < /tmp/pride-m4/schema.sql`.
6. **Admin config and pictures folder (owner).** Copy `prideAdminConfig.example.json` to
   `/database/API/util/prideAdminConfig.json` with a long random token, `chmod 600`, owned by the user Caduceus runs
   as. `sudo mkdir -p /pool/appFiles/pride/exercises`, owned by that user.
7. **Register the blueprints (Claude).** Back up `Caduceus.py` as `Caduceus.py.bak-<date>` in `/database/API/`, then
   add, beside the others:

       # Pride's routes (Code-Development/Pride server/): the admin routes for its
       # catalog importer, LAN only, with their own token; the app's routes, public
       # through Pride's tunnel hostname behind sessions (prideSession.py).
       try:
           from util.prideAdminRoutes import prideAdminBP
           app.register_blueprint(prideAdminBP, url_prefix="/api/pride-admin")
           from util.prideRoutes import prideBP
           app.register_blueprint(prideBP, url_prefix="/api/pride")
           from util.prideUserRoutes import prideUserBP
           app.register_blueprint(prideUserBP, url_prefix="/api/pride")
           from util.prideLogRoutes import prideLogBP
           app.register_blueprint(prideLogBP, url_prefix="/api/pride")
       except Exception as e:
           print(f"pride routes not loaded: {e}")

   Check it compiles, never import it (module code would run on the live box):
   `cd /database/API && /database/venv/bin/python -m py_compile Caduceus.py`.
8. **Restart (owner).** `sudo systemctl restart Caduceus.service`, then
   `journalctl -u Caduceus.service --since "-2min" --no-pager | grep -i "pride routes not loaded"` must print
   nothing. On the LAN: `/api/pride/ping` answers ok; `/api/pride/workouts` without a session answers 401 (a 404
   means the log routes did not load).
9. **First real import (Claude; the owner reads the report).** `importer/.env` with `ADMIN_BASE` (the LAN base) and
   `ADMIN_TOKEN`; a dry run (`importer\.venv\Scripts\python.exe importer\main.py`) and the report read; then
   `PUBLISH=on` once. Expect 876 added and 1721 pictures. Do this before any app is pointed at the server: an empty
   catalog answer replaces the app's copy. If a bad picture was cached, delete `importer/cache/` and run again
   (`importer/README.md`, "First real import").
10. **nginx (Claude).** Back up the site file that holds the other tunnel hostnames, then add this block beside the
    others. Its `listen` and `proxy_pass` lines must match the existing blocks' (step 1); `server_name` is Pride's
    tunnel hostname. Then `sudo nginx -t` and a reload. The tunnel's public hostname itself is the owner's to add in
    Cloudflare.

        # Pride's app API: only its own prefix through the tunnel. The admin prefix
        # (/api/pride-admin/) never matches this location and stays LAN-only.
        server {
            listen <as the other blocks>;
            server_name <the tunnel hostname>;
            location /api/pride/ {
                client_max_body_size 2m;
                # A zone-wide cache rule must never cache session-protected answers.
                add_header Cache-Control "private" always;
                proxy_pass <as the other blocks>;
                proxy_set_header Host $host;
                proxy_set_header X-Real-IP $remote_addr;
                proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                proxy_set_header X-Forwarded-Proto $scheme;
            }
            location / {
                return 404;
            }
        }
11. **From outside (Claude).** On the tunnel hostname: `/api/pride/ping` answers ok, `/api/pride/today` 401,
    `/api/pride-admin/state` 404, `/` 404. On each other public hostname in the site file, `/api/pride/ping` and
    `/api/pride-admin/state` answer 404. A signed picture's `cf-cache-status` header is not `HIT`.
12. **Login keys (owner).** One for the owner and one for the check:
    `sudo mysql prideDB -e "INSERT INTO LoginKeys (KeyValue) VALUES ('<a long random key>')"`.
13. **Live check (Claude).** `liveCheck.py` on the LAN base with `--sign-up`, then on the public base with
    `--outside`, as above. Every line PASS.
14. **Remove the check account (owner).** The foreign keys decide the order: `WorkoutExercises.ExerciseID` and
    `RoutineItems.ExerciseID` restrict, so workouts go before the account's own exercises, and programs too. The check
    deletes its own workouts and programs already, so this is a safety net:

        sudo mysql prideDB
        DELETE w FROM Workouts w JOIN Users u ON u.UserID = w.UserID WHERE u.Username = 'claude-check';
        DELETE p FROM Programs p JOIN Users u ON u.UserID = p.UserID WHERE u.Username = 'claude-check';
        DELETE e FROM Exercises e JOIN Users u ON u.UserID = e.OwnerUserID WHERE u.Username = 'claude-check';
        DELETE FROM Users WHERE Username = 'claude-check';
        DELETE FROM LoginKeys WHERE KeyValue = '<the check key>';

    Deleting the user then takes its devices, sessions, profile, equipment and suggestions with it.
15. **The app (owner).** Unzip `Pride-1.0-windows-x64.zip` (`app/release.ps1`), put `config\secrets.json` beside
    `Pride.exe` (`apiBase` the tunnel hostname's `/api/pride`, `lanApiBase` the LAN base), sign up with the key, and go
    through the spec's "Done when" at home and away.

## Facelift release

After the rollout above, the desktop facelift needs one server change: a new account starts with every piece of
equipment, and accounts that have none get it once.

1. **Copy the files (Claude).** Copy `prideRoutes.py` and `prideFillEquipment.py` the way step 2 above copies files,
   and compile them.
2. **Restart (owner).** Restart the API the usual way (step 8).
3. **Fill (Claude, with the owner's go-ahead).** `cd /database/API && /database/venv/bin/python -m util.prideFillEquipment`,
   once. It prints how many accounts it filled; running it again fills none.

## Routine planning release

Ramps (a routine item set by set) and programs on set days need three new columns, one new table, and new server
code. The migration goes first: the server now running ignores the new columns, and the new server needs them.
Programs' `days` changes shape with the new server, so the old app shows no planned days and refuses day changes until
the new app is in place: do steps 2–5 in one sitting, and don't change planned days in the old app in between.

1. **Migrate (Claude, with the owner's go-ahead).** Copy `pridePlanningMigration.py` the way step 2 above copies
   files, then `cd /database/API && /database/venv/bin/python -m util.pridePlanningMigration`, once. It prints the
   steps it ran; running it again prints "nothing to do".
2. **Copy the files (Claude).** Copy `prideChecks.py`, `prideRules.py`, `prideHistory.py`, `prideUserRoutes.py` and
   `prideLogRoutes.py` the way step 2 above copies files, and compile them.
3. **Restart (owner).** Restart the API the usual way (step 8).
4. **Check (Claude).** Run the smoke test and the live check as above; every step passes.
5. **The app (owner).** Unzip the new `Pride-1.0-windows-x64.zip` (`app/release.ps1`) over the old one, keeping
   `config\secrets.json`.
