# Pride: routine planning

Status: approved by the owner on 2026-12-01. It was designed in conversation section by section, and the owner then
reviewed the written spec. It builds on part 1 (`2026-11-05-training-design.md`) and the facelift (`2026-11-29-facelift-design.md`). Their
sections still hold except where this one says otherwise.

Routine planning changes how a routine is defined, in two ways:
- **Per-set weights ("ramps").** A routine item can give each set its own weight and rep range: bench at 135 × 10–12,
  155 × 8–10 and 175 × 6–8, instead of one target for every set.
- **Routines on set days.** A program can pin routines to weekdays (Upper on Monday and Thursday, Lower on Tuesday and
  Friday), so what Today shows on a given day is predictable.

## Why

The owner asked for both during the facelift brainstorm. Both change the routine data model and the server's rules, so
they were kept out of the facelift and designed together here.
- **Ramps.** A pyramid is how many people lift, and one constant `targetWeight` can't hold it. Log a workout already
  stores a weight for every set, so only the plan side and the rules that read it change.
- **Set days.** Next up now follows the rotation whatever the weekday (part 1 §5). Someone who trains Upper on Mondays
  wants Monday's Today to say Upper, every Monday.

## Decisions

| Topic | Decision |
|---|---|
| What a set can vary | Its weight and its rep range. Rest and unit stay one per item. |
| Storage | A child table holds per-set rows only for an item that ramps. Plain items are untouched. |
| Step-up for a ramp | The whole ramp shifts by one increment and its gaps stay: 135/155/175 → 140/160/180. |
| Stall | Unchanged: the session's best estimated one-rep max, which a ramp's top set carries. |
| Log a workout fill | Plan decision 8, applied set by set against each set's own target. |
| Mixing schedules | A program is either **In rotation** (as now) or **On set days**, never both. |
| A weekday | Holds at most one routine. A routine can hold several weekdays. |
| A day with no routine | A rest day. Today shows a rest-day card naming the next day's routine. |
| A day that passes without its workout | Nothing carries over: the calendar decides. Tuesday shows Tuesday's routine whatever happened Monday, and Monday is never mentioned. |
| Existing programs | Stay in rotation, with their routines and planned days unchanged. |
| Not in this spec | Mixing the two schedules in one program, per-set rest, per-set units. |

## 1. Per-set weights

### Data

A new table `RoutineItemSets` (`ItemID`, `SetNo` 1–20, `RepsMin`, `RepsMax`, `TargetWeight` nullable). The key is
(`ItemID`, `SetNo`), and rows cascade when the item is deleted. CHECKs match `RoutineItems`: reps 1–100 with low ≤ high,
and weight 0–2,000.

An item **ramps** when it has set rows. Then:
- it has exactly one row per set, numbered 1…`Sets`;
- the item's own `RepsMin`, `RepsMax` and `TargetWeight` are NULL;
- `TargetUnit` stays on the item, so a whole ramp is in lb or in kg;
- only `weight_reps` and `reps` items can ramp;
- for `weight_reps`, every set has a weight;
- for `reps` (optional added weight), either every set has a weight or none does. With none, it is a bodyweight ramp,
  such as pull-ups at 10, 8 and 6.

A plain item has no set rows, and every column means what it means today.

### Rules (`server/prideRules.py`)

**`setTargets(item)`** gives any item as a list of per-set targets `[{repsMin, repsMax, weight}]`. A plain item gives
`Sets` identical entries; a ramp gives its rows. The step-up, the fill and the words read this one shape, so they never
ask which kind an item is.

**The step-up (`increase`)**:
- **When:** the latest workout has at least `Sets` working sets for the item, and working set *n* (in logged order,
  warm-ups left out) reached set *n*'s `RepsMax`, at or above set *n*'s weight when it has one. Working sets beyond
  `Sets` are ignored.
- **A plain item** is judged exactly as now (part 1 §5) and proposes `weight`, a raised range, or `seconds`.
- **A weighted ramp** proposes a `shift`:
  - the increment for the exercise's region (`upper`/`full` use `UpperIncrement`, `lower` uses `LowerIncrement`),
    converted to the item's unit;
  - rounded to the nearest loadable step (5 lb or 2.5 kg), and never less than one step;
  - added to every set.
- **A bodyweight ramp** proposes a `repsShift` of 2, which raises every set's range by 2.
- **No suggestion** when any set would go above 2,000 or above 100 reps.

**The stall (`stalled`, `bestValue`):** unchanged. A ramp's best estimated one-rep max is usually its top set, and that
is what the rule already measures.

**The lifecycle** (part 1 §5) is unchanged, with one addition. Turning Set by set on or off for an item withdraws that
item's open step-up, and the item is recalculated. A shift, though, is applied to whatever weights the sets hold when it
is taken, so editing a single set's weight leaves it standing.

### Log a workout fill (`app/qml/logic/logbook.mjs`)

Plan decision 8 runs set by set against `setTargets`:
- Set *n* copies last time's working set *n* (or its last one, when last time had fewer).
- If set *n*'s target weight is now above what was lifted in set *n* last time (a step-up taken), the target wins, with
  set *n*'s bottom rep.
- With no last time, set *n* takes its own target: its weight and the bottom of its range.

For a plain item this gives exactly what it gives today.

### How it shows

**Routine editor (facelift R1).**
- **The toggle.** The item card's row of fields gains a small two-way toggle, **Same every set | Set by set**. It shows
  only for `weight_reps` and `reps` exercises.
- **Set by set:**
  - The row's Reps and Weight fields give way to one compact line per set: `Set 2   8 – 10  ×  155 lb`.
  - Sets and Rest stay on the item's row. The unit label stays one per item, and clicking it switches the whole ramp
    between lb and kg, as now.
  - **Turning it on** copies the item's current reps and weight into every set.
  - **Changing Sets** adds a copy of the last set at the end, or drops the last set.
- **Same every set:** turning Set by set off keeps the **top set's** values for every set.

**Today and Log a workout.**
- **The target line:** a ramp reads `135 → 155 → 175 lb · 10–12 / 8–10 / 6–8`. A bodyweight ramp reads
  `10–12 / 8–10 / 6–8 reps`. A plain item reads as now.
- **The suggestion chip:**
  - A shift reads "Every set topped out: try 140 → 160 → 180 lb". A reps shift reads "Every set topped out: try 2
    more reps on each".
  - Take it, Not yet and "Earned it" work as they do now. The app shows the shifted weights, worked out from the
    item's set weights and the suggestion's `shift`.

## 2. Routines on set days

### Data

- **`Programs.Schedule`:** `VARCHAR` with a CHECK, either `rotation` (the default) or `days`.
- **`ProgramDays.RoutineID`:** nullable, with an FK to `Routines` and `ON DELETE SET NULL`. The key stays
  (`ProgramID`, `Weekday`), so a weekday holds at most one routine.
- **In rotation,** `ProgramDays`' rows are the planned days, exactly as now, and `RoutineID` is ignored.
- **On set days,** a row with a `RoutineID` is that routine's day. Every other weekday is a rest day, including one
  whose routine was deleted.

**Switching between the two:**
- **To set days, with no assignments stored:** the current planned days are filled in rotation order. With Upper and
  Lower planned Mon, Tue, Thu and Fri, that gives Mon Upper, Tue Lower, Thu Upper, Fri Lower. The person starts from
  something sensible and changes what they want.
- **Back to rotation:** the days stay as the planned days. Their `RoutineID`s stay stored, so switching back again
  restores the assignments.

### Rules (`server/prideRules.py`)

`rotation` programs keep `nextUp` and `plannedDay` exactly as part 1 §5 has them. For `days` programs, by the date the
app sends:
- **`scheduledRoutine(date, days)`:** the routine assigned to that date's weekday, or `None` on a rest day.
- **Next up:**
  - today's routine, when today has one and no workout is logged today;
  - otherwise the routine of the first assigned day after today. `plannedDay` is that day.
- **`restDay`:** today has no routine and no workout logged today.
- **The calendar decides.** Nothing a past day did or didn't hold changes what any later day shows. Training Thursday's
  Upper early on Wednesday leaves Thursday as Upper, and a day that passes without a workout is never looked at.
- **`week`** adds each day's routine in days mode. `done` and `planned` keep their part 1 meanings. A past day with a
  routine and no workout carries only its routine name: no state, no mark.

### How it shows

**Today (facelift layout B):**
- **A routine's day, nothing logged yet:** the throne as now, with "Upper · planned for today".
- **A routine's day already logged, or a day after:** the throne shows the next assigned routine, "planned for
  Thursday".
- **A rest day:** a rest-day card takes the throne's place:
  - the eyebrow "Rest day";
  - a line in the voice, such as "Muscles grow on days like this.";
  - "Thursday: Upper", with a strip of that routine's first five pictures.
  - Log this workout becomes a quiet button, so training anyway is one click. It opens with the next assigned routine.
- **The "This week" panel:**
  - each row shows the weekday and, on the right, that day's routine name, with "Done" or "Today" as now ("Mon · Upper
    · Done");
  - rest days read "Rest";
  - a past day with a routine and no workout shows its routine name in `textMuted` and nothing else.
- **Rotation programs** look exactly as the facelift has them.

**Log a workout** (days mode only):
- The routine control defaults to the routine of the **chosen date**. Moving the date back to Monday picks Upper.
- On a rest date it defaults to the next assigned routine.
- Every routine and Free workout stay in the list, as now.

**Programs (facelift two-column layout):**
- **The control:** under the program's name, a segmented control, **In rotation | On set days**. Clicking it switches
  the schedule (section 2, Data).
- **On set days:**
  - **Day slots:** the seven planned-day chips become seven day slots, each showing its routine's name or "Rest".
    Clicking a slot opens a small list of the program's routines and Rest.
  - **The hint line** reads "Each day shows its own routine; the days between are for resting."
  - **The section title** "Routines, in rotation" becomes "Routines, by day". Drag still orders the cards, and that
    order fills the days on the next switch to set days.
  - **Day pills:** each routine card shows its days as small pills ("Mon · Thu") in place of the Next up pill.
  - **The heading line** reads "2 routines, on set days · Today: Upper", or "· Thursday: Upper" on a rest day.
- **The program list card** keeps "2 routines · Mon, Tue, Thu, Fri", listing the days that hold a routine.

## 3. Server routes and checks

`docs/api.md` is updated as the contract for both apps.

| Route | Change |
|---|---|
| `POST/PUT /routine-items` | Accept `ramp`: `null` or `[{repsMin, repsMax, targetWeight}]`. With a ramp, `sets` is its length (if both are sent, they must agree), and the item-level `repsMin`, `repsMax` and `targetWeight` must be absent or null. `ramp: null` turns a ramp back into a plain item. |
| Every reader of an item (programs, `/today`, `/workouts/draft`) | Items carry `ramp` (`null` for a plain item). |
| `GET/POST/PUT /programs`, `POST /programs/<id>/duplicate` | Programs carry `schedule` and `days: [{weekday, routineId}]` (`routineId` is null in rotation). Duplicate copies the schedule, the day assignments mapped onto the new routines, and the ramp rows. |
| `PUT /programs/<id>/schedule` (new) | `{schedule, days?}`. In rotation, `days` is a list of weekdays. On set days, it is `[{weekday, routineId}]`. A switch sent without `days` keeps or fills the days as section 2 says. |
| `PUT /programs/<id>/days` | Unchanged for rotation programs. A days-mode program refuses it and names `schedule`. |
| `GET /today` | Gains `schedule`, `restDay`, `today: {routineId, title} \| null` (the date's own routine on set days) and `routine: {routineId, title} \| null` on each `week` entry (set days only). `nextUp` and `plannedDay` keep their meaning: the routine to do next and its date. |
| `GET /workouts/draft` | Also takes `date=` without `routineId`. It answers with that date's routine on set days (the next assigned one on a rest date), or next up in rotation. |
| `POST /suggestions/<id>/accept` | A `shift` is added to every set row's weight; a `repsShift` raises every set's range. Other kinds are as now. |
| Suggestions in every answer | Carry `shift` and `repsShift` (null when unused). |

**Checks** (`server/prideChecks.py`, mirrored by `app/qml/logic/forms.mjs` in the same order):
- a ramp has 1–20 sets, and only a `weight_reps` or `reps` exercise takes one;
- each set's reps are 1–100, with `repsMin` ≤ `repsMax`;
- each set's weight is 0–2,000;
- weights are on every set or on none, and on every set for `weight_reps`;
- `targetUnit` is present exactly when the ramp has weights;
- `schedule` is `rotation` or `days`;
- a day slot's weekday is 0–6, each weekday at most once, and its `routineId` is a routine of the same program.

## 4. Data migration

`server/schema.sql` gains the new table and columns:
- `RoutineItemSets`, as in section 1;
- `Programs.Schedule` (default `rotation`);
- `ProgramDays.RoutineID`;
- `Suggestions.ProposedShift` (`DECIMAL(6,2)`, CHECK above 0 and up to 2,000) and `Suggestions.ProposedRepsShift`
  (`TINYINT`, CHECK 1–100).

**The live database.**
- A one-off migration in the manner of `server/prideFillEquipment.py` applies the same `ALTER`/`CREATE` statements to
  the live database on plutus.
- It is safe to run twice: it skips what already exists.
- It has a test, and it runs before the new server code is released.
- **No existing row changes:** every program stays in rotation, and every item stays plain.

The real-MySQL smoke test (`server/prideSmoke.py`) gains these steps:
- a ramp saved and read back;
- a ramp's step-up raised and taken;
- a switch to set days, with its seeding;
- a days-mode `/today` on a routine's day and on a rest day;
- a routine deleted from a day.

## 5. Words

Every new word goes into `app/qml/logic/words.mjs` and passes the banned-word tests in `app/tests/qml/tst_words.qml`
("missed", "fail", "guilt", "lazy", "should have", "behind", "skip a day", "late", "overdue"). The voice stays proud,
with a wink, and never shaming. A past day is simply quiet.

**New:**
- the editor toggle, "Same every set" and "Set by set", and the set line's "Set {n}";
- the ramp target line, "{w1} → {w2} → {w3} {unit} · {range1} / {range2} / {range3}";
- the ramp suggestion chips, "Every set topped out: try {weights}" and "Every set topped out: try 2 more reps on each";
- "In rotation" and "On set days";
- "Routines, by day";
- "Rest day" (the eyebrow) and "Rest" (a day slot, a week row);
- the rest-day line, "Muscles grow on days like this.";
- "Today: {routine}" and "{Weekday}: {routine}";
- the days-mode hint, "Each day shows its own routine; the days between are for resting.";
- "{n} routines, on set days".

**Reused:**
- `plannedFor`, `nextUp`, `thisWeek`;
- `today` and `dayDone` for the week rows;
- `suggestionChip` for plain items;
- `earnedIt`, which for a ramp is given the new weights ("Earned it: Bench press goes to 140 → 160 → 180 lb.").

## 6. Testing

- **Rules** (`server/tests/test_rules.py`), table tests:
  - `setTargets` for plain items and ramps;
  - the ramp step-up: every set at the top of its range, one set short, a partial session, extra working sets, warm-ups
    left out;
  - shift rounding in lb and kg, from either unit's increments;
  - the 2,000 and 100-rep caps, and a bodyweight ramp's reps shift;
  - a stall on a ramp;
  - days mode: a routine's day, the same day already logged, a rest day, the day after a quiet routine day (the
    calendar decides), training early, the week panel's routine names, and a deleted routine's day becoming rest.
- **Checks** (`test_checks.py`) and `forms.mjs` (qmltestrunner) cover the same cases side by side.
- **Routes** (`test_routines.py`, `test_programs.py`, `test_today.py`, `test_workouts.py`):
  - saving, reading and clearing a ramp;
  - turning Set by set off and on withdrawing the open step-up;
  - switching schedules, with the seeding and the restore;
  - duplicating a set-days program with ramps;
  - `/today` and `/workouts/draft?date=` on set days;
  - accepting a shift and a reps shift.
- **The migration:** its test runs it on the fake database twice.
- **App:**
  - `logbook.mjs` fill tests for ramps;
  - the stub server gains a ramp and a set-days program;
  - `grab.ps1` takes shots at `-Size 1280x800` and `-Size 2560x1440` of: Today on a routine's day and on a rest day,
    Programs in both schedules, the routine editor with Set by set open, Log a workout from a ramp, and the result card
    with a ramp's step-up.
- **Wording:** `tst_words` passes with the new words.
- **Before any push:** `powershell -File tools/check-public.ps1` prints clean.

## Done when

- A routine item can be set by set, with its own reps and weight on each set, and back again. Every existing item reads
  and fills exactly as before.
- Topping out every set of a ramp offers one step-up that shifts the whole ramp. Taking it moves every set, and Not yet
  leaves them alone.
- Log a workout fills a ramp set by set from last time and the targets.
- A program can be switched to On set days, starts with its planned days filled in rotation order, and switches back
  without losing either setup.
- On set days, Today shows each date's own routine, a rest-day card on days without one, and nothing carried over.
  Neither Today nor the week panel ever marks a day as missed.
- The live database is migrated, and the smoke test passes on plutus.
- All the tests above pass, and `check-public.ps1` is clean on the pushed tree.
