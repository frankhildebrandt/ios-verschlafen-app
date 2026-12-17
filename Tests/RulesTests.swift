import Foundation
import Testing
#if SWIFT_PACKAGE
@testable import Weckkern
#else
@testable import Verschlafen
#endif

let berlin: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return cal
}()

func at(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, year: Int = 2026) -> Date {
    berlin.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

func day(_ month: Int, _ day: Int) -> Day { Day(at(month, day), in: berlin) }

struct RulesTests {
    let rules = CalendarRules(holidays: [], calendar: berlin)

    @Test func weekdaysWeekendAndCustom() {
        let friday = at(12, 18, 7)
        var alarm = WakeAlarm()
        #expect(rules.upcoming(alarm, after: friday).first?.start == at(12, 21, 7))
        alarm.weekdays = Weekday.weekend
        #expect(rules.upcoming(alarm, after: friday, count: 3).map(\.start) ==
                [at(12, 19, 7), at(12, 20, 7), at(12, 26, 7)])
        alarm.weekdays = [.friday]
        #expect(rules.upcoming(alarm, after: friday).first?.start == at(12, 25, 7))
        alarm.enabled = false
        #expect(rules.upcoming(alarm, after: friday).isEmpty)
    }

    @Test func overlappingHolidayRangesAreInclusive() {
        let periods = [Holiday(first: day(12, 19), last: day(12, 23)),
                       Holiday(first: day(12, 18), last: day(12, 20))]
        let rules = CalendarRules(holidays: periods, calendar: berlin)
        let before = at(12, 17, 22)
        var alarm = WakeAlarm()
        #expect(rules.upcoming(alarm, after: before).first?.start == at(12, 24, 7))
        #expect(!rules.supportsWeeklySchedule(alarm, after: before))
        #expect(rules.supportsWeeklySchedule(alarm, after: at(12, 24)))
        alarm.holidayRule = .always
        #expect(rules.upcoming(alarm, after: before).first?.start == at(12, 18, 7))
        #expect(rules.supportsWeeklySchedule(alarm, after: before))
        alarm.holidayRule = .only
        #expect(rules.upcoming(alarm, after: before, count: 10).map(\.start) ==
                [at(12, 18, 7), at(12, 21, 7), at(12, 22, 7), at(12, 23, 7)])
        #expect(rules.upcoming(alarm, after: at(12, 23, 7)).isEmpty)
        #expect(CalendarRules(holidays: []).upcoming(alarm, after: before).isEmpty)
    }

    @Test func singleDayIsIndependentOfHolidayAndNeverRepeats() {
        let period = Holiday(first: day(12, 21), last: day(12, 21))
        let rules = CalendarRules(holidays: [period], calendar: berlin)
        let alarm = WakeAlarm(weekdays: [], singleDay: day(12, 21))
        #expect(rules.upcoming(alarm, after: at(12, 20), count: 7).map(\.start) == [at(12, 21, 7)])
        #expect(rules.upcoming(alarm, after: at(12, 21, 7)).isEmpty)
        #expect(alarm.nextSingleDay(after: at(12, 21, 7), in: berlin) == day(12, 22))
        #expect(alarm.nextSingleDay(after: at(12, 21, 6, 59), in: berlin) == day(12, 21))
    }

    @Test func deadlineAfterMidnight() {
        let alarm = WakeAlarm(time: ClockTime(23, 53), limit: ClockTime(0, 8))
        let e = Occurrence(alarm: alarm, day: day(12, 31), in: berlin)
        #expect(e.deadline == at(1, 1, 0, 8, year: 2027))
        #expect(alarm.snoozeWindow == 15)
        #expect(e.snooze(untilMinutes: 5, from: e.start) == at(12, 31, 23, 58))
        #expect(e.snooze(untilMinutes: 5, from: e.deadline.addingTimeInterval(-1)) == e.deadline)
        #expect(e.snooze(untilMinutes: 1, from: e.deadline) == nil)
        #expect(e.snooze(untilMinutes: 1, from: e.deadline.addingTimeInterval(1)) == nil)
        #expect(e.snooze(untilMinutes: 0, from: e.start) == nil)
        #expect(e.snooze(untilMinutes: 5, from: e.start.addingTimeInterval(-1)) == nil)
    }

    @Test func equalTimesPreventSnooze() throws {
        let alarm = WakeAlarm(limit: ClockTime(7, 0))
        let event = try #require(rules.upcoming(alarm, after: at(12, 16)).first)
        #expect(event.deadline == event.start)
        #expect(event.snooze(untilMinutes: 1, from: event.start) == nil)
    }

    @Test func daylightSavingTimeUsesCalendarDays() {
        let spring = day(3, 29)
        #expect(ClockTime(2, 15).on(spring, in: berlin) == at(3, 29, 3, 15))
        let gap = Occurrence(alarm: WakeAlarm(time: ClockTime(2, 50), limit: ClockTime(3, 5)), day: spring, in: berlin)
        #expect(gap.deadline == gap.start)
        let autumn = ClockTime(2, 15).on(day(10, 25), in: berlin)
        #expect(berlin.timeZone.secondsFromGMT(for: autumn) == 7200)
        let weekend = WakeAlarm(weekdays: Weekday.weekend)
        let events = rules.upcoming(weekend, after: at(3, 27), count: 2)
        #expect(events[1].start.timeIntervalSince(events[0].start) == 23 * 3600)
    }

    @Test func manySnoozesCannotOverrunLimit() {
        for offset in stride(from: 0, to: 1440, by: 13) {
            let time = ClockTime(5, 37)
            let alarm = WakeAlarm(time: time, limit: time.adding(minutes: offset))
            let event = Occurrence(alarm: alarm, day: day(12, 22), in: berlin)
            var now = event.start
            while let next = event.snooze(untilMinutes: 9, from: now) {
                #expect(now < next && next <= event.deadline)
                now = next
            }
            #expect(now == event.deadline)
        }
    }
}

struct PuzzleTests {
    @Test(arguments: PuzzleKind.allCases, Difficulty.allCases)
    func solvablePuzzles(_ kind: PuzzleKind, _ difficulty: Difficulty) {
        let settings = PuzzleSettings(kind: kind, difficulty: difficulty, rounds: 3)
        for _ in 0..<20 {
            var run = PuzzleRun(settings: settings)
            for round in 1...3 {
                #expect(run.round == round && !run.solved)
                let puzzle = run.puzzle
                #expect(Set(puzzle.keys).count == puzzle.keys.count)
                #expect(puzzle.solution.allSatisfy(puzzle.keys.contains))
                #expect(puzzle.kind != .surprise)
                let wrong = puzzle.keys.first { $0 != puzzle.solution.first }!
                for _ in 0..<(puzzle.kind == .order ? 1 : puzzle.solution.count) { _ = run.enter(wrong) }
                #expect(!run.solved && run.input.isEmpty)
                _ = run.enter(puzzle.solution[0])
                if puzzle.solution.count > 1 {
                    run.erase()
                    for character in puzzle.solution { _ = run.enter(character) }
                }
            }
            #expect(run.solved)
        }
    }

    @Test func arithmeticMatchesDisplayedProblem() {
        for difficulty in Difficulty.allCases {
            for _ in 0..<80 {
                let puzzle = Puzzle.make(PuzzleSettings(kind: .arithmetic, difficulty: difficulty))
                let terms = puzzle.prompt.split(separator: " ").compactMap { Int($0) }
                let expected = terms.count == 3 ? terms[0] * terms[1] + terms[2]
                    : (puzzle.prompt.contains("−") ? terms[0] - terms[1] : terms[0] + terms[1])
                #expect(puzzle.solution.joined() == String(expected))
            }
        }
    }
}
