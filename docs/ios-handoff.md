# Pride part 2: the iOS gym companion (handoff)

This is the starting point for a session on the owner's MacBook. Read it with `docs/api.md` (the contract) and nothing
else is needed. Part 1 (the server on plutus and the Windows desktop app in `app/`) is built and live; this file says
what part 2 is, what it reuses, what part 1 does not yet do for it, and what has to be worked out on the Mac. Where the
design spec is meant, it is `docs/superpowers/specs/2026-11-05-training-design.md` (§11 is the source of this file).

## What the app is

A phone app for use at the gym, in Qt 6.11 for iOS, in the same Superbia look and voice as the desktop app. It logs one
workout live, then sends it.

- **Start.** The first screen reads `GET /today` and offers Next up (the routine after the latest workout's). A button
  opens any other routine from `GET /routines`. Starting reads `GET /workouts/draft?routineId=<id>` and makes a
  `clientId` (a UUID) and a `startedAt` (now, UTC) for the session.
- **Set by set.** The draft's items become exercises with their sets. Each set comes filled from the item's target and
  from `last` (what was done last time); an open `suggestion` on an item is shown on its exercise ("3x12 last time: try
  140 lb"). The app only shows it; accepting or dismissing a suggestion is not part of the gym screen (the result card
  and the desktop app cover that), though `POST /suggestions/<id>/accept` and `/dismiss` are there if it proves useful.
- **Ticking a set.** The person nudges weight or reps (the two increments in the profile) and ticks the set. Ticking
  starts the rest timer from the item's `restSeconds`. The timer notifies while the phone is locked, and the screen
  stays awake during a workout. Untouched, unticked sets are left out of what is sent.
- **Swap for today.** If a machine is busy, an exercise is swapped for this session only: a picker over the cached
  catalog (and the person's own exercises), filtered by equipment, replaces the exercise in the session. The routine
  and its items on the server are never changed; the swapped exercise is sent with `itemId: null` (free), the way the
  server already saves an exercise that is not a routine item.
- **Finish.** Sends the whole workout once with `clientId`, `startedAt` and `endedAt` (UTC with a `Z`) via
  `POST /workouts`, and shows the result card from the answer: `crowns` ("New crown"), `suggestions`, and `nextUp`.
  The words come from `app/qml/logic/words.mjs` (`resultCrowned`, `crownLine`, `earnedIt`, `holdingSteady`, `nextUp`).

## What it isn't

No program or routine editing, no catalog browsing beyond the swap picker, no charts or history screens, no sign-up
(the desktop app signs people up; the phone signs in), no settings beyond units, sign-out and the keep-awake and
notification choices. Anything else stays in the desktop app.

## First server change part 2 must make: `startedAt` and `endedAt`

**`POST /workouts` does not accept them today.** Read at this commit:

- `server/prideChecks.py` `workout()` builds its clean dict from `clientId`, `performedOn`, `routineId`, `note` and
  `exercises` only; `startedAt` and `endedAt` in the body are ignored, not checked.
- `server/prideLogRoutes.py` `addWorkout()` inserts `UserID, ClientID, PerformedOn, ProgramID, RoutineID, Note`;
  `writeExercises` writes only exercises and sets.
- The columns exist (`Workouts.StartedAt` and `Workouts.EndedAt`, `DATETIME NULL`, `server/schema.sql`) and a workout is
  already answered with `startedAt` and `endedAt` as UTC with a `Z` (`prideLogRoutes.py`), always `null` now.

So the first change in part 2 is on the server, with tests, before the app depends on it: accept optional `startedAt`
and `endedAt` (ISO 8601 UTC) in `checks.workout`, refuse a bad one with `400` naming the field (not a moment, or
`endedAt` before `startedAt`, or a span longer than a day), store them in the `INSERT` (and in `PUT` if wanted), and
update the Workouts section of `docs/api.md`. The resend rule needs no change: a stored `clientId` answers the stored
workout without reading the body.

## Offline

The gym may have no signal. The app keeps the session on the phone and, at Finish, saves the finished workout (with its
`clientId`, `startedAt`, `endedAt`) to a file in the app's own storage before it tries to send it. It then sends, and
on no answer (no network, a timeout, a 5xx) keeps the file and tries again whenever the app opens or the connection
returns, with the same body and the same `clientId`, until it gets an answer. A `200` removes the file and shows the
result card (shown on the next open if it arrived in the background).

The server stores a resent `clientId` once: a `clientId` already stored for this person answers that workout the same
way and stores nothing (`docs/api.md`, Workouts). The rollout smoke test (step `log`) proved it on real MySQL, so a
resend after a lost answer cannot make a second workout. A `400` is a refusal, not a lost answer: keep the file, show
the field's message, and let the owner decide. A `401` means signed out: keep the file and ask for sign-in.

## What it reuses

The desktop app's code is the base; copy or share it, do not rewrite it. Paths are from the repository root.

| Piece | Path | Notes for the phone |
|---|---|---|
| `Api` | `app/api/Api.h`, `Api.cpp` | Requests, the `X-Session-Token` header, 401 handling (`unauthorised()`). It can probe a LAN base and a public base; on the phone give it the tunnel base only. |
| `SessionAuth` | `app/api/SessionAuth.h`, `.cpp` | Puts the token only on requests to the server's own origins. |
| `AuthNetworkFactory` | `app/api/AuthNetworkFactory.h` | Installs `SessionAuth` on the network manager. |
| `AppConfig` | `app/api/AppConfig.h` | Reads `apiBase` from a git-ignored `secrets.json` and makes the device fingerprint (SHA-256 of `QSysInfo::machineUniqueId()`). Leave `lanApiBase` out on the phone. Check what `machineUniqueId()` returns on iOS and that it is stable across launches. |
| `AccountStore` | `app/services/AccountStore.h`, `.cpp` | Per-account folder under the app's data directory (used for the pending-workout file and cached catalog). It does not hold the token on the phone; see Sign-in. |
| `Session` | `app/services/Session.h`, `.cpp` | The sign-in flow described below; take it as the model. |
| Superbia tokens | `app/assets/Preferences.h`, `.cpp` | The values below. |
| Words | `app/qml/logic/words.mjs` | Every word the app shows lives here. Add new ones here, in the same voice (see Voice). |
| Units | `app/qml/logic/units.mjs` | `weight`, `distance`, `duration`, `parseDuration`, `target`, `number`: show a set in the unit it was entered in. |
| Heading font | `app/assets/fonts/Cinzel/Cinzel.ttf` (with `OFL.txt`, `SOURCE.txt`) | Headings only; body text uses the platform font (Segoe UI is the desktop's, so choose the iOS system font). |
| Icon | `app/assets/icons/prideAppIcon.png` | 236 x 224 pixels (read from the PNG header). Not square and far below 1024 x 1024, so **a 1024 x 1024 export is still needed for the App Store**: redraw or upscale the crown on black (no transparency, no rounded corners; iOS rounds them) and put it in the asset catalog. |

Superbia token values, by their `Preferences` names (spec §7): `backgroundPrimary #0E0B14`, `backgroundSecondary #1A1424`,
`backgroundTertiary #251C33`, `surfaceArt #120E19`, `accentColor #8E5CF5`, `accentDeep #6B3FD9`, `accentSubtle #2B1F45`,
`goldColor #E3B341`, `borderColor #2F2542`, `textPrimary #EDE7F6`, `textSecondary #C4B8DA`, `textMuted #8A7FA0`,
`dangerColor #E5484D`, `successColor #4FBF8B`. Gold is only for crowns and suggestions.

Voice: proud, with a wink, never shaming. "New crown" for a record, "Earned it" for an accepted step up, "Holding steady"
for a stall, "Next up" on Today. Missed days, failure and guilt are not in the vocabulary; words the app shows must not
contain any of these (also inside longer words): missed, fail, guilt, lazy, should have, behind, skip a day, late,
overdue.

## Sign-in: HTTPS only, token in the keychain

How the desktop signs in (`app/services/Session.cpp`): on start it posts `{fingerprint}` to `/device/identify`. A known
device answers `{status:"ok", UID, username, token}` and is signed in; an unknown one answers `{status:"new"}`, and the
person signs in with username and password (`POST /auth` with `{username, password, fingerprint}`), which links the
device to the account. Later launches identify silently. The server keeps only a token's SHA-256 (`server/prideSession.py`);
the token exists only on the device.

Decisions for the phone, approved by the owner:

- **Only through the tunnel.** The fingerprint in `/auth` and `/device/identify` signs a device in, so it is sent only
  over HTTPS. The phone's `apiBase` is the tunnel hostname (ask the owner); it never uses the LAN's plain HTTP address,
  at home or away. `/api/pride-admin` is not reachable through the tunnel and is not for this app.
- **The session token belongs in the keychain**, not in a plain file. On a signed-out answer or sign-out, delete it.
- No host name, address or login goes in the repository. `secrets.json` (git-ignored) holds `apiBase`; make the iOS
  build read it from a bundled, git-ignored copy.

## Routes it needs, by `docs/api.md` section

- **Conventions**: header, 401, 400 refusal shape, UTC moments, the 5xx through the tunnel.
- **Account**: `POST /device/identify`, `POST /auth`, `POST /signout`.
- **Profile**: `GET /profile` (units and the two increments for the nudge buttons).
- **Today**: `GET /today?date=YYYY-MM-DD` (the phone's local date).
- **Workouts**: `GET /routines`, `GET /workouts/draft`, `POST /workouts`. Its body, set rules and limits are in that
  section; `startedAt` and `endedAt` need the server change above.
- **Catalog**: `GET /catalog?version=<v>` (cache it, keep the version) and `GET /pictures/<name>` (a name never changes
  meaning, so keep pictures for good) for the swap picker.
- **Own exercises**: `GET /exercises`, so the swap picker can offer the person's own.
- **Suggestions**: `POST /suggestions/<id>/accept` and `/dismiss`, only if the result card offers them.

Not needed: Programs, Routines and items, Starters, Progress and records, Admin.

## Platform notes to work out on the Mac

None of this has been tried; each is a thing to settle first, in roughly this order.

1. **The Qt for iOS kit.** Install Qt 6.11 with the iOS target and Xcode, build the C++ foundations and QML for an iOS
   kit (CMake generates the Xcode project). Check that `QtNetwork` TLS works against the tunnel, that the Cinzel font
   loads from resources, and what `QSysInfo::machineUniqueId()` gives.
2. **Signing.** An Apple developer team, a bundle id, a provisioning profile and a device for testing. Note what the free
   tier allows (a short-lived profile) against the paid programme (TestFlight, the App Store).
3. **Keep the screen awake** during a workout. Qt has no direct call; the usual route is a small Objective-C++ file that
   sets `UIApplication.idleTimerDisabled`, switched on at Start and off at Finish.
4. **Local notifications for the rest timer**, delivered while locked: schedule a `UNUserNotificationCenter` request for
   the moment the rest ends (a timer in the app stops when the app is suspended), ask permission the first time, and
   cancel it if the set is un-ticked or the next one starts. Also Objective-C++ glue.
5. **Keychain** storage for the session token (`SecItemAdd`/`SecItemCopyMatching`, Objective-C++ or a small wrapper).
   Decide the accessibility class (after first unlock suits a gym phone).
6. **App Store assets**: the 1024 x 1024 icon above, launch screen, screenshots, and a privacy statement (the app sends
   a hashed device id and the person's workouts to the owner's own server).

## First steps for the Mac session

1. Read this file and `docs/api.md`. Check out the `ios` branch.
2. Make the server change for `startedAt` and `endedAt` first, test-first (`server/`, pytest), and update `docs/api.md`.
3. Build an iOS shell that signs in over the tunnel, stores the token in the keychain, and shows Today.
4. Add the workout session, the offline file, the rest timer and notification, then the result card.
