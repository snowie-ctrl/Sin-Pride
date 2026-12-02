import QtQuick
import QtTest
import "../../qml/logic/words.mjs" as Words

TestCase {
    name: "Words"

    function test_routinesInRotation() {
        compare(Words.routinesInRotation(2), "2 routines, in rotation")
        compare(Words.routinesInRotation(1), "1 routine, in rotation")
        compare(Words.create, "Create")
    }

    function test_catalogWordsReadAsPridesOwn() {
        compare(Words.valueLabel("measure", "weight_reps"), "Weight × reps")
        compare(Words.valueLabel("measure", "distance_time"), "Distance and time")
        compare(Words.valueLabel("level", "expert"), "Expert")
        compare(Words.valueLabel("region", "full"), "Full body")
        compare(Words.valueLabel("equipment", "pull-up bar"), "Pull-up bar")
        compare(Words.valueLabel("muscle", "middle back"), "Middle back")
        // A word nobody taught the app still shows, as it came.
        compare(Words.valueLabel("measure", "laps"), "laps")
        compare(Words.listLabel("muscle", ["biceps", "lower back"]), "Biceps, Lower back")
        compare(Words.listLabel("muscle", []), "")
    }

    function test_aTileCaptionNeverStartsWithASeparator() {
        compare(Words.tileCaption(["biceps"], "weight_reps"), "Biceps · Weight × reps")
        compare(Words.tileCaption([], "time"), "Time")
        compare(Words.tileCaption(["lats", "biceps"], ""), "Lats, Biceps")
    }

    function test_anUnreadableCatalogHasWords() {
        compare(Words.failure("bad_reply"), "Pride sent a catalog this app can't read. Try again later.")
    }

    function test_unitChipsReadAsThePersonSaysThem() {
        compare(Words.unitLabel("lb"), "lb")
        compare(Words.unitLabel("km"), "km")
        compare(Words.unitLabel("mi"), "mi")
        compare(Words.unitLabel("m"), "m")
    }

    function test_counts() {
        compare(Words.countLabel(1), "1 exercise")
        compare(Words.countLabel(873), "873 exercises")
        compare(Words.shownOf(3, 873), "3 of 873 exercises")
        compare(Words.shownOf(873, 873), "873 exercises")
        compare(Words.pictureCount(0, 2), "1 of 2")
    }

    function test_creditNamesTheSourceAndItsLicence() {
        verify(Words.creditLine("free-exercise-db", "Unlicense").indexOf("public domain") > 0)
        verify(Words.creditLine("free-exercise-db", "Unlicense").indexOf("Unlicense") > 0)
        compare(Words.creditLine("wger", "CC-BY-SA 4.0"), "From wger (CC-BY-SA 4.0).")
        compare(Words.creditLine("own", ""), "From own.")
    }

    function test_everySignInCodeHasWords() {
        for (const code of ["invalid_credentials", "invalid_key", "username_taken", "bad_form", "too_many",
                            "network", "bad_reply", "server"])
            verify(Words.signInError(code).length > 0, code)
        compare(Words.signInError("invalid_credentials"), "Wrong username or password")
        compare(Words.signInError("something new"), Words.signInError("server"))
        for (const code of ["not_yours", "this_device", "network", "server"])
            verify(Words.deviceError(code).length > 0, code)
        compare(Words.failure("network"), "Can't reach Pride right now. Nothing was lost; try again.")
    }

    function test_theVoiceNeverShames() {
        const banned = ["missed", "fail", "guilt", "lazy", "should have", "behind", "skip a day", "late", "overdue"]
        // Strings inside the arrays and objects the module exports (weekday names, labels) count too.
        const check = (value, where) => {
            if (typeof value === "string") {
                for (const word of banned)
                    verify(value.toLowerCase().indexOf(word) < 0, where + " says " + word)
            } else if (value !== null && typeof value === "object") {
                for (const inner of Object.keys(value))
                    check(value[inner], where + "." + inner)
            }
        }
        for (const key of Object.keys(Words))
            check(Words[key], key)
    }

    function test_plannedDaysReadAsDays() {
        compare(Words.plannedFor("2026-11-18", "2026-11-18"), "planned for today")
        compare(Words.plannedFor("2026-11-19", "2026-11-18"), "planned for tomorrow")
        compare(Words.plannedFor("2026-11-20", "2026-11-18"), "planned for Friday")
        compare(Words.plannedFor(null, "2026-11-18"), "whenever you're ready")
        compare(Words.weekdayShort(0), "Mon")
        compare(Words.weekdayLong(6), "Sunday")
    }

    function test_everySaveProblemHasWords() {
        compare(Words.saveProblem("invalid", "sets"), Words.fieldProblem("sets"))
        compare(Words.saveProblem("limit", "program"), Words.limitReached("program"))
        compare(Words.saveProblem("network", ""), Words.failure("network"))
        for (const code of ["not_found", "unavailable", "server", "something new"])
            verify(Words.saveProblem(code, "").length > 0, code)
        for (const field of ["title", "note", "sets", "repsMin", "repsMax", "targetWeight", "targetUnit",
                             "targetSeconds", "targetDistance", "distanceUnit", "restSeconds", "name", "measure",
                             "primary", "secondary", "equipment", "steps", "upperIncrement", "lowerIncrement",
                             "daysPerWeek", "days", "exerciseId", "order", "made-up"])
            verify(Words.fieldProblem(field).length > 0, field)
    }

    function test_logLeftOut() {
        compare(Words.logLeftOut(1), "1 exercise in this routine has left the catalog, so it isn't here. Swap it in the routine editor.")
        compare(Words.logLeftOut(2), "2 exercises in this routine have left the catalog, so they aren't here. Swap them in the routine editor.")
        const banned = ["missed", "fail", "guilt", "lazy", "should have", "behind", "skip a day", "late", "overdue"]
        for (const n of [1, 2])
            for (const word of banned)
                verify(Words.logLeftOut(n).toLowerCase().indexOf(word) < 0)
    }

    function test_loggingWords() {
        compare(Words.logDay("2026-11-17", "2026-11-17"), "Today · Tue 17 Nov")
        compare(Words.logDay("2026-11-16", "2026-11-17"), "Yesterday · Mon 16 Nov")
        compare(Words.logDay("2026-11-02", "2026-11-17"), "Mon 2 Nov")
        compare(Words.longDay("2026-11-17"), "Tue 17 Nov")
        compare(Words.logSummary(10, 3), "10 sets · 3 exercises")
        compare(Words.logSummary(1, 1), "1 set · 1 exercise")
        compare(Words.suggestionChip("3×12", "140 lb"), "3×12 last time: try 140 lb")
        compare(Words.suggestionChip("", "140 lb"), "Try 140 lb")
        compare(Words.workoutTitle(null), "Free workout")
        compare(Words.workoutTitle("Upper"), "Upper")
        compare(Words.crownWhen("2026-11-16", "2026-11-17"), "New crown · Mon")
        compare(Words.crownWhen("2026-11-17", "2026-11-17"), "New crown · today")
        compare(Words.crownWhen("2026-11-02", "2026-11-17"), "New crown · Mon 2 Nov")
        compare(Words.crownWhen("2026-11-11", "2026-11-17"), "New crown · Wed")
        compare(Words.crownWhen("2026-11-10", "2026-11-17"), "New crown · Tue 10 Nov")
        for (const kind of ["heaviest", "e1rm", "reps", "time", "distance", "pace"])
            verify(Words.recordLabel(kind).length > 0, kind)
        for (const field of ["performedOn", "exercises", "weight", "weightUnit", "reps", "seconds", "distance",
                             "clientId", "itemId", "routineId", "kind"])
            verify(Words.fieldProblem(field) !== Words.fieldProblem("made-up"), field)
        verify(Words.failure("closed").length > 0)
        compare(Words.earnedIt("Barbell Row", "140 lb"), "Earned it: Barbell Row goes to 140 lb.")
    }

    function test_theFaceliftsSharedWords() {
        compare(Words.routineSummary(6, 18), "6 exercises · 18 sets")
        compare(Words.routineSummary(1, 1), "1 exercise · 1 set")
        compare(Words.backCrumb("Upper/Lower"), "‹ Upper/Lower")
        compare(Words.more, "More")
    }

    function test_routineEditorWords() {
        compare(Words.addExercisesTitle, "Add exercises")
        compare(Words.inThisRoutine, "In this routine")
        compare(Words.addANote, "+ Add a note")
        compare(Words.equipmentMine, "Mine")
        compare(Words.equipmentEverything, "Everything")
    }

    function test_faceliftProgressWords() {
        compare(Words.weekBarDay("2026-11-16"), "16 Nov")
        compare(Words.weekBarDay("2026-03-01"), "1 Mar")
        verify(Words.progressEmptyWhat.length > 0)
    }

    function test_routinePlanningWords() {
        compare(Words.sameEverySet, "Same every set")
        compare(Words.setBySet, "Set by set")
        compare(Words.setNumber(2), "Set 2")
        compare(Words.inRotation, "In rotation")
        compare(Words.onSetDays, "On set days")
        compare(Words.routinesByDay, "Routines, by day")
        compare(Words.restDayEyebrow, "Rest day")
        compare(Words.restWord, "Rest")
        compare(Words.restDayLine, "Muscles grow on days like this.")
        compare(Words.todayRoutine("Upper"), "Today: Upper")
        compare(Words.dayRoutine(3, "Upper"), "Thursday: Upper")
        compare(Words.setDaysHint, "Each day shows its own routine; the days between are for resting.")
        compare(Words.routinesOnSetDays(2), "2 routines, on set days")
        compare(Words.routinesOnSetDays(1), "1 routine, on set days")
    }

    function test_rampWords() {
        const ramp = { targetUnit: "lb", ramp: [{ repsMin: 10, repsMax: 12, targetWeight: 135 },
                                                { repsMin: 8, repsMax: 10, targetWeight: 155 },
                                                { repsMin: 6, repsMax: 8, targetWeight: 175 }] }
        compare(Words.rampTarget(ramp), "135 → 155 → 175 lb · 10–12 / 8–10 / 6–8")
        const bodyweight = { targetUnit: null, ramp: [{ repsMin: 10, repsMax: 12, targetWeight: null },
                                                      { repsMin: 8, repsMax: 8, targetWeight: null }] }
        compare(Words.rampTarget(bodyweight), "10–12 / 8 reps")
        compare(Words.rampTarget({ targetUnit: "kg", ramp: [{ repsMin: 5, repsMax: 5, targetWeight: 62.5 }] }), "62.5 kg · 5")
        compare(Words.rampWeights([140, 160, 180], "lb"), "140 → 160 → 180 lb")
        compare(Words.rampShiftBy("5 lb"), "+5 lb on every set")
        compare(Words.moreRepsEach(2), "2 more reps on each")
        compare(Words.rampChip("140 → 160 → 180 lb"), "Every set topped out: try 140 → 160 → 180 lb")
        compare(Words.rampRepsChip, "Every set topped out: try 2 more reps on each")
        compare(Words.earnedIt("Bench press", Words.rampWeights([140, 160, 180], "lb")),
                "Earned it: Bench press goes to 140 → 160 → 180 lb.")
        compare(Words.earnedRepsEach("Pull-up", 2), "Earned it: Pull-up goes up 2 reps on every set.")
        compare(Words.earnedShiftBy("Bench press", "5 lb"), "Earned it: Bench press goes up 5 lb on every set.")
        compare(Words.rampNeedsWeight, "Give every set a weight")
        compare(Words.fieldProblem("shift"), "Your sets changed since; this step-up no longer fits")
        verify(Words.fieldProblem("ramp") !== Words.fieldProblem("made-up"))
        verify(Words.fieldProblem("schedule") !== Words.fieldProblem("made-up"))
    }

    function test_routinePlanningFunctionsNeverShame() {
        const banned = ["missed", "fail", "guilt", "lazy", "should have", "behind", "skip a day", "late", "overdue"]
        const said = [Words.setNumber(3), Words.todayRoutine("Lower"), Words.dayRoutine(0, "Upper"),
                      Words.routinesOnSetDays(4), Words.rampShiftBy("2.5 kg"), Words.moreRepsEach(2),
                      Words.rampChip("x"), Words.rampWeights([1], "kg"), Words.fieldProblem("ramp"),
                      Words.fieldProblem("schedule"),
                      Words.earnedRepsEach("x", 2), Words.earnedShiftBy("x", "5 lb"), Words.rampNeedsWeight,
                      Words.fieldProblem("shift"),
                      Words.rampTarget({ targetUnit: null, ramp: [{ repsMin: 1, repsMax: 2, targetWeight: null }] })]
        for (const text of said)
            for (const word of banned)
                verify(text.toLowerCase().indexOf(word) < 0, text + " says " + word)
    }
}
