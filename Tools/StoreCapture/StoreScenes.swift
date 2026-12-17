// Entry point for the separate simulator build made by prepare.sh.
// Uses the production views with example data. No AlarmKit or sensor access.
#if DEBUG && targetEnvironment(simulator)
import SwiftUI

enum AppTab { case alarms, holidays, protection }

@main
struct StoreScenes: App {
    @State private var engine = AlarmEngine(device: PreviewDevice(), repository: PreviewBook())
    @State private var tab: AppTab = scene == "holidays" ? .holidays : .alarms

    static let scene = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("Screen=") }
        .map { String($0.dropFirst(7)) } ?? "home"

    var body: some Scene {
        WindowGroup {
            Group {
                switch Self.scene {
                case "math", "steps", "captcha", "snooze", "order":
                    exampleWake
                default:
                    TabView(selection: $tab) {
                        Tab("Wecker", systemImage: "alarm.fill", value: .alarms) { AlarmList() }
                        Tab("Urlaub", systemImage: "beach.umbrella.fill", value: .holidays) { Holidays() }
                        Tab("Schutz", systemImage: "shield.lefthalf.filled", value: .protection) {
                            Protection(selected: $tab)
                        }
                    }
                    .tint(Ink.peach)
                }
            }
            .environment(engine)
            .environment(\.locale, German.locale)
            .environment(\.calendar, Calendar.localGregorian)
            .dynamicTypeSize(Self.scene == "compact" ? .small : .large)
            .fontDesign(.rounded)
            .preferredColorScheme(.dark)
            .task { await engine.refresh() }
        }
    }

    private var exampleWake: some View {
        let scene = Self.scene
        var alarm = PreviewBook.work
        alarm.options.method = scene == "steps" ? .steps : .puzzle
        alarm.puzzle.kind = scene == "captcha" ? .captcha : scene == "order" ? .order : .arithmetic
        alarm.puzzle.rounds = scene == "math" ? 2 : 1
        let now = Date.now
        let time = ClockTime(now)
        let atLimit = scene == "math" || scene == "steps"
        alarm.time = time.adding(minutes: atLimit ? -20 : -2)
        alarm.limit = alarm.time.adding(minutes: 20)
        let event = Occurrence(alarm: alarm, day: Day(now.addingTimeInterval(atLimit ? -1200 : -120)))
        var session = WakeSession(occurrence: event)
        if scene == "snooze" { session.quietUntil = now.addingTimeInterval(277) }
        return WakeView(session: session, alarm: alarm, now: now)
    }
}

@MainActor private final class PreviewBook: AlarmRepository {
    static let work = WakeAlarm(name: "Arbeitstage", time: .init(7, 0), limit: .init(7, 20),
                                sound: .apricotSky, motion: .init(shakeToSnooze: true))

    var data: AlarmBook
    init() {
        let weekend = WakeAlarm(name: "Wochenende", time: .init(9, 0), limit: .init(9, 30),
                                weekdays: Weekday.weekend, holidayRule: StoreScenes.scene == "holidays" ? .always : .pause,
                                puzzle: .init(kind: .captcha, difficulty: .easy), sound: .openWindow)
        let trips = WakeAlarm(name: "Urlaub", time: .init(9, 30), limit: .init(10, 0),
                              weekdays: Weekday.weekdays, holidayRule: .only, snoozeMinutes: 10,
                              sound: .outOfBed)
        let day = Day(.now)
        let holidays = [
            Holiday(name: "Winterpause", first: day.adding(6), last: day.adding(16)),
            Holiday(name: "Auszeit am Meer", first: day.adding(139), last: day.adding(149))
        ]
        let alarms = StoreScenes.scene == "holidays" ? [Self.work, weekend, trips] : [Self.work, weekend]
        data = AlarmBook(alarms: alarms, holidays: holidays)
    }
    func load() throws -> AlarmBook { data }
    func save(_ book: AlarmBook) throws { data = book }
}

private struct PreviewDevice: AlarmDevice {
    var permission: AlarmPermission { .allowed }
    func askPermission() async throws -> AlarmPermission { .allowed }
    func inventory() async throws -> [UUID: DeviceState] { [:] }
    func schedule(_ booking: Booking) async throws {}
    func cancel(_ id: UUID) async throws {}
    func stop(_ id: UUID) async throws {}
}
#endif
