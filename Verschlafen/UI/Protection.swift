import SwiftUI

struct Protection: View {
    @Environment(AlarmEngine.self) private var engine
    private var defaults = WakeDefaults()
    @State private var settings = PuzzleSettings()
    @State private var practicing = false
    @State private var confirming = false
    @State private var planning = false
    @State private var testSound = AlarmSound.sunrise
    @State private var error: String?
    @Binding var selected: AppTab
    private var testWindow: Int { testSound.isSong ? 7 : 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                PageHeading(title: "Verschlafschutz", subtitle: "Wach werden")
                AlarmStatus()
                MovementOptions(options: defaults.binding, title: "Standard für neue Wecker")
                Text("Diese Vorgaben gelten auch für den Testwecker. Deine bisherigen Wecker änderst du einzeln unter „Meine Wecker“.")
                    .font(.footnote).foregroundStyle(Ink.muted).padding(.top, -12)
                PuzzleOptions(settings: $settings) { practicing = true }
                Text("Die Übung ist lautlos. Die Rätselauswahl hier gilt für die Übung und den Testwecker.")
                    .font(.footnote).foregroundStyle(Ink.muted).padding(.top, -12)
                VStack(spacing: 10) {
                    HStack {
                        Label("Testton", systemImage: "music.note")
                        Spacer()
                        Picker("Ton für den Testwecker", selection: $testSound) {
                            ForEach(AlarmSound.allCases, id: \.self) { sound in
                                Text(sound.title).tag(sound)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 4)
                    Button { confirming = true } label: {
                        ActionLabel(title: "Echten Wecker testen", icon: "speaker.wave.2.fill")
                    }
                    .buttonStyle(PressStyle())
                }
                .disabled(planning)
                VStack(alignment: .leading, spacing: 16) {
                    tip("alarm.fill", color: Ink.peach, title: "Weckzeit",
                        body: "In der Weckansicht kannst du Snooze antippen. Ist Schütteln aktiviert, kannst du dein iPhone auch zwei- bis dreimal schütteln.")
                    Divider()
                    tip("iphone.radiowaves.left.and.right", color: Ink.peach, title: "Bei gesperrtem Display",
                        body: "„Stopp“ startet die eingestellte Snooze-Pause. Sie endet spätestens zur Verschlafzeit. Du musst das iPhone dafür nicht schütteln.")
                    Divider()
                    tip("lock.fill", color: Ink.lavender, title: "Verschlafzeit",
                        body: "Ab jetzt klingelt es nach „Stopp“ direkt wieder, bis du die Aufgabe geschafft hast. Bei ausgeschaltetem Snooze gilt das schon ab der Weckzeit.")
                    Divider()
                    tip("figure.walk", color: Ink.mint, title: "Aufgabe schaffen",
                        body: "Löse die gewählte Aufgabe oder erreiche dein Schrittziel. Dann entfallen alle Folgealarme für dieses Aufstehen.")
                }
                .padding(17).panel()
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeading(title: "Gut zu wissen")
                    Text("Wenn iOS eine Gerätetaste als „Stopp“ meldet, gilt dieselbe Regel. Sobald Snooze gesperrt ist, plant Verschlafen den Folgealarm für zwei Sekunden später. Den genauen Start bestimmt iOS.")
                    Text("Läuft der Weckton der App beim Sperren weiter, kannst du auch schütteln. Wenn iOS die App pausiert, kann sie Bewegung nicht erkennen.")
                    Text("Schritte seit dem Klingeln kann dein iPhone auch nachträglich melden. Öffne die App, falls das Ziel bei gesperrtem Display nicht sofort erkannt wird.")
                    Text("Prüfe die Lautstärke für Klingel- und Hinweistöne sowie für Medien. Verstecke oder sperre die App nicht mit Face ID.")
                    Text("Bei Urlaubsausnahmen werden Termine im Voraus einzeln geplant. Öffne die App nach einer Reise oder längerer Pause, damit sie den Plan aktualisieren kann.")
                    if let horizon = plannedThrough {
                        Label("Urlaubsplan mindestens bis \(German.day(horizon, year: true)) vorgemerkt.",
                              systemImage: "calendar.badge.clock").foregroundStyle(Ink.mint)
                    }
                }
                .font(.footnote).foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 26)
        }
        .background(NightSky())
        .fullScreenCover(isPresented: $practicing) { PracticeView(settings: settings) }
        .confirmationDialog("Einen echten Testwecker stellen?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Testwecker stellen") { scheduleTest() }
        } message: {
            Text("In 1–2 Minuten hörst du „\(testSound.title)“, auch bei Lautlos. \(testSound.isSong ? "Sperre das iPhone, um den ganzen Song zu testen. Die Verschlafzeit greift nach \(testWindow) Minuten." : "Du hast eine Minute bis zur Verschlafzeit.") \(defaults.value.instruction)")
        }
        .errorNotice($error, settings: engine.permission == .denied)
    }

    private var plannedThrough: Date? {
        let rules = CalendarRules(holidays: engine.book.holidays)
        return engine.book.alarms.compactMap { alarm -> Date? in
            guard alarm.enabled, !alarm.isOnce, !rules.supportsWeeklySchedule(alarm, after: .now) else { return nil }
            return engine.book.bookings.filter {
                $0.delivery.alarmID == alarm.id && $0.delivery.kind == .wake
            }.map(\.date).max()
        }.min()
    }

    private func tip(_ icon: String, color: Color, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            SymbolTile(name: icon, color: color)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(body).font(.subheadline).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func scheduleTest() {
        guard !planning else { return }
        planning = true
        let date = Date.now.addingTimeInterval(120)
        let time = ClockTime(date)
        let alarm = WakeAlarm(name: "Testwecker", time: time, limit: time.adding(minutes: testWindow), weekdays: [],
                              singleDay: Day(date), snoozeMinutes: 1, puzzle: settings,
                              sound: testSound, motion: defaults.value)
        Task {
            defer { planning = false }
            do {
                try await engine.perform(.saveAlarm(alarm))
                selected = .alarms
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
