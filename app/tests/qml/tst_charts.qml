import QtQuick
import QtTest
import "../../qml/logic/charts.mjs" as Charts

TestCase {
    name: "Charts"

    function test_pointsSpanTheWidthAndTheValues() {
        const plotted = Charts.plot([100, null, 120, 110], 320, 200, 20)
        compare(plotted.low, 100)
        compare(plotted.high, 120)
        compare(plotted.points.length, 3)              // the workout with no value is left out
        compare(plotted.points[0].x, 20)
        compare(plotted.points[0].y, 180)              // the lowest sits at the bottom
        compare(plotted.points[1].index, 2)
        compare(plotted.points[1].x, 20 + 280 * 2 / 3)
        compare(plotted.points[1].y, 20)               // the highest at the top
        compare(plotted.points[2].x, 300)
    }

    function test_oneValueOrEqualValuesSitInTheMiddle() {
        const one = Charts.plot([50], 320, 200, 20)
        compare(one.points[0].x, 160)
        compare(one.points[0].y, 100)
        compare(Charts.plot([50, 50], 320, 200, 20).points[1].y, 100)
        compare(Charts.plot([null], 320, 200, 20).points.length, 0)
        compare(Charts.plot([], 320, 200, 20).low, null)
    }

    function test_workoutsPerWeekByTheWeekStart() {
        const history = [{ performedOn: "2026-11-17" }, { performedOn: "2026-11-16" }, { performedOn: "2026-11-15" },
                         { performedOn: "2026-11-09" }, { performedOn: "2026-08-01" }]
        const weeks = Charts.weekly(history, "mon", "2026-11-17", 3)
        compare(weeks.map(w => w.start), ["2026-11-02", "2026-11-09", "2026-11-16"])
        compare(weeks.map(w => w.count), [0, 2, 2])
        const sundays = Charts.weekly(history, "sun", "2026-11-17", 2)
        compare(sundays.map(w => w.start), ["2026-11-08", "2026-11-15"])
        compare(sundays.map(w => w.count), [1, 3])
    }

    function test_whereAValueAndAWorkoutSit() {
        compare(Charts.yOf(140, 10, 110, 130, 150), 60)
        compare(Charts.yOf(5, 0, 100, 5, 5), 50)            // a flat range sits in the middle
        compare(Charts.xOf(0, 3, 10, 110), 10)
        compare(Charts.xOf(2, 3, 10, 110), 110)
        compare(Charts.xOf(0, 1, 10, 110), 60)              // one workout sits in the middle
    }

    function test_theValueAxisIsOnRoundSteps() {
        const best = Charts.axis(135, 140, 4)
        compare(best.ticks, [134, 136, 138, 140])
        compare(best.low, 134)
        compare(best.high, 140)
        compare(Charts.axis(3360, 4860, 4).ticks, [3000, 3500, 4000, 4500, 5000])
        compare(Charts.axis(50, 50, 4).ticks, [45, 50, 55])   // one value gets a step either side
        compare(Charts.axis(null, null, 4).ticks, [])
        const flat = Charts.axis(0, 0, 4)                      // all zeros never print a negative
        verify(flat.ticks.every(t => t >= 0))
        compare(flat.ticks[0], 0)
    }

    function test_pointsSitOnTheAxisInsideTheirBox() {
        const plotted = Charts.plotIn([135, null, 140], 64, 22, 300, 236, 134, 140)
        compare(plotted.low, 135)
        compare(plotted.high, 140)
        compare(plotted.points.length, 2)
        compare(plotted.points[0].x, 64)
        fuzzyCompare(plotted.points[0].y, 22 + 214 * 5 / 6, 0.001)
        compare(plotted.points[1].index, 2)
        compare(plotted.points[1].x, 300)
        compare(plotted.points[1].y, 22)
        compare(Charts.plotIn([], 0, 0, 100, 100, null, null).points.length, 0)
    }

    function test_dateLabelsThinOutFromTheNewest() {
        compare(Charts.dateMarks(12, 6), [1, 3, 5, 7, 9, 11])
        compare(Charts.dateMarks(2, 6), [0, 1])
        compare(Charts.dateMarks(1, 6), [0])
        compare(Charts.dateMarks(0, 6), [])
        compare(Charts.dateMarks(5, 0), [4])
    }
}
