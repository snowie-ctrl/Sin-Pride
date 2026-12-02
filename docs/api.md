# Pride API (part 1)

The contract between Pride's apps (the desktop app in `app/`, and the iOS app of part 2) and the routes on plutus:
`server/prideRoutes.py` and `server/prideUserRoutes.py` at `/api/pride` and, for the catalog importer only, `server/prideAdminRoutes.py` at
`/api/pride-admin`. The desktop app's stub (`app/tests/stub/stub_server.py`) imitates `/api/pride`. Milestones 1
to 3's routes are below, with routine planning's ramps and set days
(`docs/superpowers/specs/2026-12-01-routine-planning-design.md`); each later change adds its own.

## Conventions

- JSON bodies. Every answer has `status`: `"ok"`, `"error"`, or a named outcome (`"new"`, `"invalid_key"`, …). Errors
  carry `message`. Data is under `data`, except the sign-in answers, which put `UID`, `username` and `token` beside
  `status` (Gluttony's shape).
- Every route needs the header `X-Session-Token` except `GET /ping`, `POST /auth` and `POST /device/identify`.
  Without a live session: `401 {"status":"error","message":"not signed in"}`, which the app takes as "signed out".
- The server keeps only a token's SHA-256; the token itself exists only on the device.
- The device fingerprint (SHA-256 of the machine id) is sent only in the bodies of `POST /auth` and `POST /device/identify`; it signs the device in, so a client should send it only over HTTPS where it can (the iOS app always does).
- `POST /auth` allows 5 attempts a minute and `POST /device/identify` 10, per caller: `429 "too many attempts"`.
- A 5xx through the tunnel is `{"status":"error","message":"server error"}`; at home it names the cause.
- Dates are ISO 8601; moments are UTC with a `Z`.
- A refusal of what was sent is `400 {status:"error", field, message}`, naming the body field. An id that is not the
  caller's is `404 "not found"`. Past a limit: `409 {status:"limit", field, message}`; a suggestion no longer open: `409 {status:"closed", message}`.

## Account

| Route | Body | Answer |
|---|---|---|
| `GET /ping` | | `{"status":"ok"}` |
| `POST /device/identify` | `{fingerprint}` | known device: `{status:"ok", UID, username, token}`; unknown: `{status:"new"}`; `400 "missing fingerprint"` when none is sent |
| `POST /auth` | `{username, password, fingerprint, key?}` | `{status:"ok", UID, username, token}`. With `key` it signs up (and makes the person's profile, intro pending): `403 invalid_key` for an unknown or used key, `409 username_taken`, `400` for a username outside 3–32 characters or a password outside 8–256. Without `key`: `401 invalid_credentials` (also for an unknown username or a password over 256 characters). |
| `POST /signout` | none | `{status:"ok"}`. The server reads no body: the device is the one the presented session was made for (a fingerprint sent anyway is ignored), so only that device is forgotten and its sessions end, and the presented session always ends. There is no `400`; the session is the only thing it needs. |
| `GET /devices` | | `data: [{id, label, current, lastSignIn}]`, newest first. `id` is the first 16 hex of the fingerprint's SHA-256; the fingerprint itself never leaves the server. `lastSignIn` is when the device's newest session began (null when it has none). |
| `DELETE /devices/<id>` | | `{status:"ok"}`, that device signed out and forgotten (an id that is none of this person's devices is nothing to remove, also `ok`); `400` for the device asking (it signs out instead); `404` for an id that is not 16 hex |

## Catalog

`GET /catalog?version=<v>` → `data: {version, exercises: [exercise]}`, or `data: {version, unchanged: true}` when
`<v>` is the current version. `version` is `null` while nothing has been imported (and `exercises` is `[]`).

An exercise:

```json
{"id": 12, "key": "Barbell_Curl", "source": "free-exercise-db", "licence": "Unlicense",
 "name": "Barbell Curl", "category": "strength", "level": "beginner",
 "measure": "weight_reps", "region": "upper", "removed": false,
 "primary": ["biceps"], "secondary": ["forearms"], "equipment": ["barbell"],
 "steps": ["Stand up with your torso upright…", "…"],
 "pictures": ["0123456789abcdef0123.jpg", "…"]}
```

- Every catalog exercise is listed, ordered by name. One that has gone from its source has `removed: true`: history
  still names it, but browsing and search leave it out.
- Words: `measure` is `weight_reps`, `reps`, `time` or `distance_time`; `region` is `upper`, `lower` or `full`;
  `equipment` words are `barbell`, `dumbbell`, `kettlebell`, `machine`, `cable`, `bands`, `bodyweight`, `bench`,
  `pull-up bar`, `other`; muscles, `category` and `level` are free-exercise-db's.
- A person's own exercises are not here; they are at `/api/pride/exercises` (see Own exercises).

`GET /pictures/<name>` → the JPEG, `Cache-Control: private, max-age=86400`; `404` for a name that is not
`<20 hex>.jpg` or not there. A picture's name is the first 20 hex of the SHA-1 of its bytes, so a name never changes
meaning and the app can keep a copy for good.

## Own exercises

A person's own exercises, at `/api/pride/exercises`; every route needs a session and sees only that person's.

| Route | Body | Answer |
|---|---|---|
| `GET /exercises` | | `data: [own exercise]` by name, hidden ones included |
| `POST /exercises` | `{name, measure, primary, secondary?, equipment, steps?}` | `data: own exercise`; `409` (`status: "limit"`) at 200 shown own exercises |
| `PUT /exercises/<id>` | as POST | `data: own exercise` |
| `DELETE /exercises/<id>` | | `data: {routinesTouched, hidden}` |

An own exercise is the catalog's exercise shape with `source: "own"`, `key: "own-<16 hex>"`, `licence`, `category` and
`level` `null`, `pictures: []`, `region` from the primary muscles, and `removed` true once hidden:

```json
{"id": 900, "key": "own-0123456789abcdef", "source": "own", "licence": null,
 "name": "Sandbag Carry", "category": null, "level": null,
 "measure": "distance_time", "region": "upper", "removed": false,
 "primary": ["forearms"], "secondary": ["traps"], "equipment": ["other"],
 "steps": ["Pick it up.", "Walk."], "pictures": []}
```

A refused field is `400` naming it; an id that is not the person's, or is hidden, is `404`. The measure can't change
once a routine item or a workout names the exercise (`400`, field `measure`). Deleting one takes it out of the
person's routines, then deletes it, or hides it (`removed: true`) when a workout names it; `routinesTouched` is how
many routines it was taken out of.

## Profile

| Route | Body | Answer |
|---|---|---|
| `GET /profile` | | `data: profile` (a person with no profile row gets one made with the defaults) |
| `PUT /profile` | any of the profile's keys (`equipment` replaces the whole list) | `data: profile`. Units changed without increments: the increments become that unit's defaults (5/10 lb, 2.5/5 kg). |

A profile: `{units, goal, daysPerWeek, upperIncrement, lowerIncrement, weekStart, introState, equipment: [words]}`;
`equipment` is in the catalog's equipment order and the increments are numbers (0.25 to 100 in steps of 0.25; days a
week 2 to 6).

## Programs

A person's programs, at `/api/pride/programs`; every route needs a session and sees only that person's. Every write
to a program answers with the whole program, so the app replaces its copy; activate and delete answer with the list.

| Route | Body | Answer |
|---|---|---|
| `GET /programs` | | `data: [program row]` by creation |
| `POST /programs` | `{title}` | `data: program` (the person's first is active); `409` (`status: "limit"`) at 20 programs |
| `GET /programs/<id>` | | `data: program` |
| `PUT /programs/<id>` | `{title}` | `data: program` |
| `POST /programs/<id>/duplicate` | | `data: program` (new, not active); `409` at 20 programs |
| `DELETE /programs/<id>` | | `data: [program row]` |
| `POST /programs/<id>/activate` | | `data: [program row]` |
| `PUT /programs/<id>/days` | `{days: [weekdays]}` | `data: program`; `400` naming `schedule` for a program on set days |
| `PUT /programs/<id>/schedule` | `{schedule, days?}` | `data: program` |

Weekdays are 0 (Monday) to 6 (Sunday). A program, a program row and an item (absent targets are `null`):

```json
{"id": 5, "title": "Upper/Lower", "active": true, "starterKey": "upperLower", "schedule": "days",
 "days": [{"weekday": 0, "routineId": 50}, {"weekday": 3, "routineId": 51}],
 "updatedAt": "2026-11-15T09:00:00Z",
 "routines": [{"id": 50, "title": "Upper", "items": [
   {"id": 500, "exerciseId": 12, "sets": 3, "repsMin": 8, "repsMax": 12, "targetWeight": 135.0,
    "targetUnit": "lb", "targetSeconds": null, "targetDistance": null, "distanceUnit": null,
    "restSeconds": 90, "note": null, "ramp": null}]},
   {"id": 51, "title": "Lower", "items": []}]}
```

```json
{"id": 5, "title": "Upper/Lower", "active": true, "starterKey": "upperLower", "schedule": "days",
 "days": [{"weekday": 0, "routineId": 50}, {"weekday": 3, "routineId": 51}],
 "routineCount": 2, "updatedAt": "2026-11-15T09:00:00Z"}
```

The first program a person makes is active. Duplicate makes "<title> copy" (60 characters at most), not active, with
the same schedule, days (their routines mapped onto the copy's), routines and items (ramps included). Deleting the
active program leaves none active. A refused field is `400` naming it (a blank or over-long `title`, `days` that are
not distinct weekdays 0 to 6); an id that is not the person's is `404`.

A program's `schedule` is `rotation` (the default; every program made before routine planning is one) or `days`.
`days` is sorted by weekday, `[{weekday, routineId}]`:
- **In rotation** the weekdays are the planned days, and next up follows the rotation whatever the day. A
  `routineId` may still be set there: it is an assignment kept from set days, so switching back restores it. The app
  ignores it.
- **On set days** each listed weekday holds that routine, and every weekday not listed is a rest day. A weekday holds
  at most one routine; a routine may hold several weekdays. A deleted routine's weekday becomes a rest day: it is left
  out of `days`.

`PUT /programs/<id>/schedule` `{schedule, days?}`:
- `schedule: "rotation"` with `days: [weekdays]` sets the planned days, with no routine on any.
- `schedule: "days"` with `days: [{weekday, routineId}]` sets each day's routine. Each `routineId` must be a routine of
  this program, and each weekday may appear once (`400` naming `days`).
- Without `days`, a switch to set days keeps the assignments stored from before; with none stored, it fills the
  planned days in rotation order (with Upper and Lower planned on Mon, Tue, Thu and Fri: Mon Upper, Tue Lower, Thu
  Upper, Fri Lower). A switch to rotation without `days` keeps the days as they are.
- A `schedule` other than `rotation` or `days` is `400` naming `schedule`.

`PUT /programs/<id>/days` sets a rotation program's planned days; each weekday that stays keeps the routine stored on
it. For a program on set days it is `400` naming `schedule`: send its days to `/schedule`.

## Routines and items

A program's routines and their exercises, at `/api/pride/routines` and `/api/pride/routine-items`; every route needs a
session and sees only that person's. Every write answers with the whole program (see Programs). New routines and items
go last; a reorder sends the whole new order, refused (`400`, field `order`) unless it lists exactly the program's
routines (or the routine's items), each once.

| Route | Body | Answer |
|---|---|---|
| `POST /routines` | `{programId, title}` | `data: program`; `409` (`status: "limit"`) at 14 routines |
| `PUT /routines/<id>` | `{title}` | `data: program` |
| `DELETE /routines/<id>` | | `data: program` (its items go with it) |
| `POST /routines/reorder` | `{programId, order: [ids]}` | `data: program` |
| `POST /routine-items` | `{routineId, exerciseId, ...targets?}` | `data: program`; `409` at 30 items |
| `PUT /routine-items/<id>` | every target field | `data: program` |
| `DELETE /routine-items/<id>` | | `data: program` |
| `POST /routine-items/reorder` | `{routineId, order: [ids]}` | `data: program` |

A new item's targets default by its exercise's measure and the person's goal (3 sets of the goal's rep range; 3 x 30 s;
one set for distance and time); targets sent with it replace those. `PUT` sends every target: one left out is cleared
(`ramp` left out means a plain item). Only exercises in the catalog or the person's own, not hidden, can be added; one
hidden later stays in its routines. A refused field is `400` naming it; an id that is not the person's is `404`.

An item may **ramp**: `ramp` is `null` for a plain item, or one entry per set, set 1 first,
`[{repsMin, repsMax, targetWeight}]`, as `"ramp": [{"repsMin": 10, "repsMax": 12, "targetWeight": 135.0},
{"repsMin": 8, "repsMax": 10, "targetWeight": 155.0}, {"repsMin": 6, "repsMax": 8, "targetWeight": 175.0}]`. Rules:
- **Measures:** only weight × reps and reps exercises can ramp.
- **Sets:** a ramp has 1 to 20 sets, and `sets` is its length. `sets` may be left out, or must match.
- **Item-level fields:** `repsMin`, `repsMax` and `targetWeight` are `null` on a ramped item.
- **Weights:** for weight × reps, every set has a weight. For reps, every set has one or none does; none is a
  bodyweight ramp.
- **Unit:** `targetUnit` holds the ramp's unit when it has weights, and is `null` when it has none.
- **Refusals on the item:** a ramped item sent with a non-null `repsMin`, `repsMax` or `targetWeight` is `400` naming
  that field. A ramp with weights and no `targetUnit` (or one that is not lb or kg), or a `targetUnit` with an
  unweighted ramp, is `400` naming `targetUnit`.
- **Refusals:** a problem with the ramp itself is `400` naming `ramp`, with the message naming the set
  ("set 2: repsMax must be at least repsMin"); a `sets` that doesn't match names `sets`.

A `PUT` that turns an item from plain to ramp, or back, or changes a ramp's unit, withdraws the item's open step-up
and settles its suggestions again, as the item now stands.

## Starters

| Route | Body | Answer |
|---|---|---|
| `GET /starters` | | `data: [starter]` (Foundations, Upper/Lower, Push/Pull/Legs) |
| `POST /starters/<key>/adopt` | | `data: program` (new, the active one); `404` for an unknown key; `409` (`status: "limit"`) at 20 programs; `409` (`status: "unavailable"`) when none of its exercises are in the catalog |

A starter: `{key, title, blurb, suggested, variant, days, routines: [{title, items: [{exerciseId, name, measure, sets, repsMin, repsMax, targetSeconds, restSeconds}]}], missing: [keys]}`.

Each starter is filled for the caller: the variant their equipment allows (gym, dumbbell, bodyweight), the planned weekdays for their days a week, 3 sets of their goal's rep range (timed items keep their own seconds), 90 s rest for weight × reps and 60 s otherwise. An exercise not in the catalog is left out and listed in `missing`. `suggested` marks the starter for their days a week. Adopting makes a new program, the active one. A routine whose exercises are all missing from the catalog comes back with no items (the starters are left as written); the rest of the starter is still adopted.

## Today

| Route | Body | Answer |
|---|---|---|
| `GET /today?date=YYYY-MM-DD` | | `data: {program, nextUp, plannedDay, week, crowns}`; `400` naming `date` when it is missing or not a date |

`date` is the app's local date. The answer: `program` is `{id, title}` or `null` (no active program); `schedule` is
the active program's (`rotation` or `days`), or `null`; `nextUp` is `{routineId, title, items: [item]}` or `null`;
`plannedDay` is a date or `null`; `restDay` is true or false; `today` is `{routineId, title}` or `null`; `week` is
`[{date, weekday, planned, done, routine}]`; `crowns` is `[record]`.

- **In rotation:** `nextUp` is the routine after the latest workout's in the active program (by rotation, wrapping
  round), or the first. `plannedDay` is the first planned weekday from `date`, `date` itself unless a workout is
  already logged that day. `restDay` is false, `today` is `null`, and every `routine` in `week` is `null`.
- **On set days:** the calendar decides, and nothing carries over from a day that passed without its workout.
  - `nextUp` is the routine of the first day from `date` whose weekday holds a routine (`date` itself unless a
    workout is already logged that day), and `plannedDay` is that day; both are `null` when no weekday holds one.
  - `restDay` is true when `date`'s weekday holds no routine and no workout is logged that day. `nextUp` is still
    filled then, as the next day's routine.
  - `today` is `date`'s own routine, logged or not.
  - Each `week` day's `routine` is its weekday's routine (`{routineId, title}`, `null` on a rest day), past days
    included.

`week` is the 7 days from the profile's week start holding `date`: `done` when any workout is logged that day;
`planned` only on `date` and later, never on a done day, and on set days only on a day holding a routine. Each `nextUp`
item also carries `measure`, `last` and `suggestion` (as a draft item; see Workouts), and the answer carries
`crowns`: the three latest crowns, newest first (see Progress).

## Workouts

A person's finished workouts, at `/api/pride/workouts`; every route needs a session and sees only that person's
(`prideLogRoutes.py`).

| Route | Body | Answer |
|---|---|---|
| `GET /routines` | | `data: [{id, title, programId, programTitle, active}]`: every routine of the person, the active program's first, each program's in rotation order (the Log page's menu) |
| `GET /workouts/draft?routineId=<id>` or `?date=YYYY-MM-DD` | | `data: {routineId, title, programId, items: [draft item], leftOut}`; by `date`, the active program's routine for that date (on set days the date's own, or on a rest date the first assigned day's after it; in rotation next up), or `data: null` with no active program or nothing to follow; `routineId` wins when both are sent; `400` naming `routineId` with neither, or `date` when it is not a date; `404` for a routine that is not the person's |
| `GET /workouts` | | `data: [workout row]`, newest first (by date, then by when it was saved) |
| `GET /workouts/<id>` | | `data: workout` |
| `POST /workouts` | a workout | `data: {workout, crowns: [crown], suggestions: [suggestion], nextUp: {routineId, title} \| null}` (`nextUp` is the routine after this one: on set days, the routine of the first assigned day after the workout's `performedOn`). A `clientId` already stored for this person answers that workout the same way, storing nothing; one another person used is `400` naming `clientId`. |
| `PUT /workouts/<id>` | a workout (`clientId` may be left out) | as POST. The date, note, exercises and sets are replaced; the routine stays as logged. |
| `DELETE /workouts/<id>` | | `data: {deleted: id, nextUp}`; `nextUp` as for POST, after the deleted workout's date |

A workout as sent: `{clientId, performedOn, routineId, note, exercises: [{exerciseId, itemId, note, sets: [set]}]}`.
`clientId` is a UUID the app makes, so a resend is stored once. `performedOn` is the person's own date, at most
tomorrow by the server's. `routineId` is `null` for a free workout; the program is taken from the routine. `itemId`
is the routine item an exercise was planned as, or `null`. A routine or item that is not the person's (say, deleted
on another device meanwhile) is not refused: the link is dropped and the workout or exercise saved as free.

A set: `{warmup, weight, weightUnit, reps, seconds, distance, distanceUnit}`, by the exercise's measure: weight ×
reps needs `weight` (0 to 2,000) with `weightUnit` (`lb`/`kg`) and `reps` (1 to 1,000); reps needs `reps` and may
carry a weight; time needs `seconds` (1 to 36,000); distance and time needs `distance` (above 0, up to 1,000, with
`distanceUnit` `km`/`mi`/`m`), `seconds`, or both. Fields the measure does not log must be `null` or absent. 1 to 20
sets an exercise, 1 to 30 exercises a workout, a routine item at most once. Each set keeps the number and unit as
entered. A refused field is `400` naming it.

A workout as answered: `{id, clientId, performedOn, startedAt, endedAt, programId, routineId, title, note,
createdAt, updatedAt, exercises: [{exerciseId, itemId, measure, note, sets: [set]}]}`; `title` is the routine's,
`null` for a free workout or a routine since deleted. A workout row: `{id, performedOn, routineId, title, note,
exerciseCount, setCount, updatedAt}`. A draft item: a routine item (see Programs) with `measure`, `last` (`{workoutId,
performedOn, sets: [set]}`: the latest workout that logged this item, or else this exercise; `null` when none) and
`suggestion` (its open suggestion or `null`).

`leftOut` is how many of the routine's items name an exercise that has left the catalog (hidden by an import, or an own
exercise hidden); they are not in `items`, since saving one would be refused.

Saving, editing or deleting a workout settles the suggestions of every routine item it logged (see Suggestions). The
result card's `crowns` are the records this workout beat (see Progress); an exercise's first workout earns none.
`suggestions` are the open ones based on this workout.

## Progress and records

| Route | Body | Answer |
|---|---|---|
| `GET /progress/<exerciseId>` | | `data: {exerciseId, measure, units, points: [point], records: [record], recent: [{workoutId, performedOn, sets: [set]}]}`; `404` for an exercise that is neither the catalog's nor the person's |
| `GET /records` | | `data: [{exerciseId, measure, lastOn, records: [record]}]`, every exercise the person has logged, the most recently logged first |

Records are worked out from the logged sets each time, never stored. By measure: weight × reps has `heaviest` and
`e1rm` (the best estimated one-rep max, Epley, from sets of 12 reps or fewer); reps has `reps` and, with added
weight, `heaviest`; time has `time`; distance and time has `distance` and `pace` (the fewest seconds a km). Warm-ups
never count; comparisons convert to kg and km; on a tie the earlier set keeps it. A record: `{kind, workoutId,
performedOn, weight, weightUnit, reps, seconds, distance, distanceUnit, estimate, estimateUnit}`, the set as it was
entered; `estimate` (in the person's units) only for `e1rm`. A crown is a record with `exerciseId`: a workout earns
one when its best set of a kind beats every set logged before it (an earlier date, or the same date saved earlier);
an exercise's first workout earns none.

A point is one workout, oldest first: `{workoutId, performedOn, value, best, estimate, volume, crowns: [kinds]}`.
`value` is the best set in the person's units (a weight; reps; seconds; km, or mi when the person uses lb), `best`
that set, `estimate` the best estimated one-rep max and `volume` the weight × reps of the working sets (both in the
person's units, `null` where they do not apply), `crowns` the kinds of record it set.

## Suggestions

| Route | Body | Answer |
|---|---|---|
| `POST /suggestions/<id>/accept` | | `data: {suggestion, programId}`: the proposed target written onto the routine item (a `shift` or `repsShift` added to every set of its ramp); `400` naming `kind` for a stall, or `shift` when the ramp has changed so that the step-up no longer fits it; `409 {status:"closed"}` when it is no longer open |
| `POST /suggestions/<id>/dismiss` | | `data: {suggestion}`; `409 {status:"closed"}` |

A suggestion: `{id, itemId, kind, weight, unit, repsMin, repsMax, seconds, shift, repsShift, basedOn, state}`.
`kind` is `increase` or `stall`:
- **`increase`** (a step-up) proposes one of these:
  - `weight` and `unit`;
  - `repsMin` and `repsMax`;
  - `seconds`;
  - for a ramp, `shift` and `unit` (add `shift` to every set's weight);
  - for a bodyweight ramp, `repsShift` (add it to every set's `repsMin` and `repsMax`; always 2).

  The fields it doesn't use are `null`.
- **`stall`** proposes nothing; the app shows a tip.

`state` is `open`, `accepted`, `dismissed` or `withdrawn`. Suggestions are made when a workout is saved, edited or
deleted, for each routine item it logged, by the item's latest workout:
- **Step-up:** every planned set done as a working set and each at the top of the rep range, at or above the target
  weight; the proposal is the target (or, with none, the lightest set) plus the profile's increment for the
  exercise's region (upper and full: the upper one), rounded to 5 lb or 2.5 kg and at least one step up. Reps with no
  added weight: the range up 2. Time: 10 seconds more. Distance and time: none.
- **A ramp's step-up:** working set n (warm-ups left out, in the order logged) at the top of set n's own range, at or
  above set n's own weight, for every planned set. The whole ramp shifts: by the region's increment in the ramp's
  unit, rounded to 5 lb or 2.5 kg and at least one step (`shift`), or for a bodyweight ramp by 2 reps on every set
  (`repsShift`). None when a set would pass 2,000 or 100 reps.
- **Stall:** at least four workouts, and the last three brought nothing above the best before them; once made, none
  again until a workout improves on everything before it. A ramp's best is its best set's estimated one-rep max, as
  for any item.
- At most one open per item; a newer one withdraws it, and so does a latest workout that no longer earns it. A
  step-up dismissed or taken is not made again for the same workout.

Taking a `shift` adds it to every set's weight of the ramp as it stands when taken; taking a `repsShift` raises every
set's range. If the ramp has changed so that this would pass the limits, the answer is `400` naming `shift`.

## Admin (`/api/pride-admin`, LAN only)

For the catalog importer (`importer/`). The tunnel never routes this prefix. Every request needs `X-Admin-Token`, the
token in `server/prideAdminConfig.json` on plutus (never committed); without it: `401`. A request carrying `CF-Connecting-IP` (anything the tunnel carries) is refused `404` before the token is looked at, so the prefix is LAN only in the server itself, not only in the proxy.

| Route | Body | Answer |
|---|---|---|
| `GET /state` | | `{status:"ok", version, exercises: [{source, key, name, hash, removed}]}`: every catalog row, for the change report |
| `GET /pictures` | | `{status:"ok", pictures: [name]}`: the pictures the server has |
| `PUT /pictures/<name>` | the JPEG's bytes | `{status:"ok", stored: name}`; `400` when the name is not `<20 hex>.jpg`, the bytes are not a JPEG or do not hash to the name; `413` over 2 MB. Sending one already there is `ok`. |
| `POST /import` | `{source, exercises: [import exercise]}`: `source` is once for the whole batch (1 to 40 lowercase letters, digits or dashes; not `own`), and an import exercise is an exercise as above without `id`, `source` and `removed`, plus `hash` (40 hex, the importer's hash of the exercise's content). Checks, each naming the field on a `400`: at most 5000 exercises per import; `key` 1 to 100 characters and unique within the batch; `name` 1 to 120 and `licence` 1 to 80 (not blank); `category`, `level`, `measure`, `region` one of the words above; `primary` and `equipment` at least one known word, each word once; `secondary` known words, each once, none already in `primary`; `steps` at most 50, each 1 to 1000 characters (not blank); `pictures` at most 10, distinct, each `<20 hex>.jpg`; `hash` 40 hex. | `{status:"ok", added, changed, unchanged, hidden, version}`. The whole source in one transaction: new keys are added, changed ones replaced, ones missing from the batch hidden, hidden ones that return shown again. `400` naming the first exercise that fails a check, or a picture the server does not have yet; `409` when it would hide more than 10% of the source's visible exercises. Nothing is written on any refusal. |
