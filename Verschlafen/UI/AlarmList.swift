import SwiftUI

struct AlarmList: View {
    @Environment(AlarmEngine.self) private var engine
    private var defaults = WakeDefaults()
    @State private var draft: WakeAlarm?
    @State private var failure: String?
    @State private var switching: Set<UUID> = []
    @State private var deleting: WakeAlarm?

    var body: some View {
        TimelineView(.everyMinute) { timer in
            let now = timer.date
            DawnScroll {
                VStack(alignment: .leading, spacing: 20) {
                    PageHeading(title: "Verschlafen", subtitle: "\(German.weekday(now)), \(German.day(now))",
                                addTitle: "Wecker hinzufügen") { draft = WakeAlarm(motion: defaults.value) }
                    let wakes = engine.permission == .allowed ? engine.book.confirmedWakes(after: now) : []
                    let next = wakes.first
                    Button {
                        draft = next.flatMap { engine.book.alarm($0.alarmID) } ?? WakeAlarm(motion: defaults.value)
                    } label: {
                        NextWake(now: now, event: next)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityHint(next == nil ? "Neuen Wecker erstellen" : "Nächsten Wecker bearbeiten")
                    .padding(.top, 18)
                    .padding(.bottom, 44)

                    if engine.permission == .denied || engine.warning != nil || engine.capacityLimited {
                        AlarmStatus(inline: true)
                    }
                    if engine.book.alarms.isEmpty {
                        QuickStart(draft: $draft, now: now, options: defaults.value)
                    } else {
                        VStack(spacing: 12) {
                            SectionHeading(title: "Meine Wecker", detail: "\(Set(wakes.map(\.alarmID)).count) geplant")
                            ForEach(engine.book.alarms) { alarm in
                                AlarmRow(
                                    alarm: alarm, holidays: engine.book.holidays, now: now,
                                    busy: switching.contains(alarm.id),
                                    edit: { draft = alarm },
                                    toggle: { switchAlarm(alarm, on: $0) }
                                )
                                .contextMenu {
                                    Button("Bearbeiten", systemImage: "pencil") { draft = alarm }
                                    Button("Duplizieren", systemImage: "plus.square.on.square") {
                                        var copy = alarm
                                        copy.id = UUID()
                                        copy.enabled = true
                                        draft = copy
                                    }
                                    Button("Löschen", systemImage: "trash", role: .destructive) { deleting = alarm }
                                }
                            }
                            Button { draft = WakeAlarm(motion: defaults.value) } label: {
                                Label("Wecker hinzufügen", systemImage: "plus.circle.fill")
                                    .font(.headline)
                                    .foregroundStyle(Ink.peach)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .sheet(item: $draft) { alarm in AlarmEditor(initial: alarm) }
        .confirmationDialog("Wecker löschen?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { alarm in
            Button("\(alarm.title) löschen", role: .destructive) {
                Task {
                    do { try await engine.perform(.removeAlarm(alarm.id)) }
                    catch { failure = error.localizedDescription }
                }
            }
        }
        .errorNotice($failure, settings: engine.permission == .denied)
    }

    private func switchAlarm(_ current: WakeAlarm, on: Bool) {
        var changed = current
        changed.enabled = on
        if changed.isOnce && on {
            let next = changed.nextSingleDay(after: .now)
            changed.singleDay = max(changed.singleDay ?? next, next)
        }
        switching.insert(current.id)
        Task {
            defer { switching.remove(current.id) }
            do { try await engine.perform(.saveAlarm(changed)) }
            catch { failure = error.localizedDescription }
        }
    }
}

private struct NextWake: View {
    let now: Date
    let event: Occurrence?
    @Environment(\.dynamicTypeSize) private var type

    private var greeting: String {
        switch Calendar.localGregorian.component(.hour, from: now) {
        case 5..<11: "Guten Morgen"
        case 11..<18: "Hallo!"
        case 18..<22: "Guten Abend"
        default: "Gute Nacht"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if let event {
                    Label("Nächster Wecker", systemImage: "alarm.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.peach)
                    Text(ClockTime(event.start).description)
                        .font(.system(size: 74, weight: .semibold, design: .rounded))
                        .monospacedDigit().tracking(-2)
                        .contentTransition(.numericText())
                    Text(German.relativeDay(event.start, now: now))
                        .font(.headline)
                    Text(German.duration(to: event.start, now: now))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .padding(.top, 2)
                } else {
                    Text(greeting)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text("Kein Wecker aktiv")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.84))
                        .padding(.top, 4)
                    HStack(spacing: 8) {
                        Image(systemName: "alarm.fill")
                        Text("Wecker stellen")
                        Image(systemName: "arrow.right").font(.footnote.bold())
                    }
                    .font(.headline)
                    .foregroundStyle(Ink.peach)
                    .padding(.top, 24)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .shadow(color: Ink.night.opacity(0.6), radius: 5, y: 1)
            Spacer(minLength: 0).containerRelativeFrame(.horizontal) { width, _ in
                width * (type.isAccessibilitySize ? 0.1 : 0.335)
            }
        }
        .frame(minHeight: 160)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct QuickStart: View {
    @Binding var draft: WakeAlarm?
    let now: Date
    let options: WakeOptions

    private var templates: [WakeAlarm] {
        let one = WakeAlarm(name: "Einmalig", time: .init(8, 0), limit: .init(8, 10), weekdays: [],
                            puzzle: .init(kind: .order, difficulty: .easy), sound: .pulse)
        return [
            WakeAlarm(name: "Arbeitstage"),
            WakeAlarm(name: "Wochenende", time: .init(9, 0), limit: .init(9, 30), weekdays: Weekday.weekend,
                      puzzle: .init(kind: .captcha, difficulty: .easy), sound: .bells),
            one
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "Schnellstart")
            ForEach(Array(templates.enumerated()), id: \.offset) { index, alarm in
                Button {
                    var copy = alarm
                    copy.options = options
                    if copy.isOnce { copy.singleDay = copy.nextSingleDay(after: now) }
                    draft = copy
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: ["briefcase.fill", "cup.and.saucer.fill", "sunrise.fill"][index])
                            .font(.title3.weight(.semibold))
                            .foregroundStyle([Ink.peach, Ink.lavender, Ink.mint][index])
                            .frame(width: 32)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(alarm.title).font(.headline)
                            Text(alarm.isOnce ? "Frei wählbarer Tag" : alarm.repeatTitle)
                                .foregroundStyle(Ink.muted)
                                .font(.subheadline)
                        }
                        Spacer(minLength: 0)
                        Text(alarm.time.description)
                            .font(.system(.title3, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Ink.muted)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.vertical, 11)
                    .padding(.horizontal, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityHint("Vorlage anpassen und speichern")
                if index < templates.count - 1 {
                    Divider().padding(.leading, 47)
                }
            }
            Label {
                Text("Jeder Wecker bleibt aktiv, bis du seine Aufgabe geschafft hast.")
            } icon: {
                Image(systemName: "checkmark.shield.fill").foregroundStyle(Ink.peach)
            }
            .foregroundStyle(Ink.muted)
            .font(.footnote)
            .padding(.horizontal, 5)
            .padding(.top, 4)
        }
    }
}

private struct AlarmRow: View {
    let alarm: WakeAlarm
    let holidays: [Holiday]
    let now: Date
    let busy: Bool
    let edit: () -> Void
    let toggle: @MainActor @Sendable (Bool) -> Void

    private var repeatLabel: String {
        if alarm.isOnce, let day = alarm.singleDay {
            return "Einmalig · \(German.day(day.date()))"
        }
        return alarm.repeatTitle
    }

    private var holidayStatus: String? {
        guard alarm.enabled, !alarm.isOnce else { return nil }
        if alarm.holidayRule == .only {
            let next = CalendarRules(holidays: holidays).upcoming(alarm, after: now).first
            return next == nil ? "Wartet auf passenden Urlaubstag" : "Nur im Urlaub"
        }
        if alarm.holidayRule == .pause, let holiday = holidays.first(where: { $0.contains(Day(now)) }) {
            return "Pausiert · \(holiday.title)"
        }
        return nil
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 11) {
                        Text(alarm.time.description)
                            .font(.system(size: 40, weight: .medium, design: .rounded)).monospacedDigit()
                        Label(alarm.limit.description, systemImage: "shield.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(Ink.peach)
                            .labelStyle(.titleAndIcon)
                            .accessibilityLabel("Verschlafzeit \(alarm.limit.description)")
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    HStack(spacing: 6) {
                        Text(alarm.title).fontWeight(.semibold)
                        Text("· \(repeatLabel)").foregroundStyle(Ink.muted)
                    }
                    .font(.subheadline).lineLimit(2)
                    HStack(spacing: 15) {
                        if alarm.options.method != .steps {
                            Label(alarm.puzzle.kind.title, systemImage: alarm.puzzle.kind.symbol)
                        }
                        if alarm.options.method.usesSteps {
                            Label("\(alarm.options.goal.rawValue)", systemImage: "figure.walk")
                                .accessibilityLabel("\(alarm.options.goal.rawValue) Schritte")
                        }
                        if alarm.snoozeMinutes > 0 && alarm.snoozeWindow > 0 {
                            Label("\(alarm.snoozeMinutes) Min.", systemImage: alarm.options.shakeToSnooze
                                  ? "iphone.radiowaves.left.and.right" : "zzz")
                                .accessibilityHint(alarm.options.shakeToSnooze ? "Schütteln für Snooze" : "")
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Ink.muted)
                    if alarm.sound.isSong {
                        Label(alarm.sound.title, systemImage: "music.note")
                            .font(.footnote).foregroundStyle(Ink.lavender)
                    }
                    if let holidayStatus {
                        Label(holidayStatus, systemImage: "beach.umbrella.fill")
                            .font(.footnote).foregroundStyle(Ink.mint)
                    }
                }
                .opacity(alarm.enabled ? 1 : 0.58)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Wecker bearbeiten")
            if busy {
                ProgressView().frame(width: 52)
            } else {
                Toggle(alarm.title, isOn: Binding(get: { alarm.enabled }, set: toggle))
                    .labelsHidden()
                    .accessibilityLabel("Wecker um \(alarm.time.description)")
                    .tint(Ink.peach)
            }
        }
        .padding(.horizontal, 19)
        .padding(.vertical, 16)
        .panel()
    }
}

struct AlarmStatus: View {
    @Environment(AlarmEngine.self) private var engine
    @State private var error: String?
    var inline = false

    var body: some View {
        let allowed = engine.permission == .allowed
        let needsHelp = !allowed || engine.warning != nil || engine.capacityLimited
        let color = needsHelp ? Ink.peach : Ink.mint
        Button {
            if engine.permission == .denied { openSettings() }
            else {
                Task {
                    do { try await engine.perform(.authorize) }
                    catch { self.error = error.localizedDescription }
                }
            }
        } label: {
            HStack(spacing: 13) {
                if inline {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color)
                } else {
                    SymbolTile(name: needsHelp ? "exclamationmark.triangle.fill" : "checkmark.shield.fill", color: color)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(allowed ? (needsHelp ? "Planung prüfen" : "Wecker erlaubt") : "Wecker erlauben")
                        .font(.headline)
                    Text(details).font(.footnote).foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: allowed ? "arrow.clockwise" : "chevron.right")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(color)
            }
            .padding(inline ? 3 : 16)
            .background {
                if !inline { Color.clear.panel() }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .errorNotice($error, settings: engine.permission == .denied)
    }

    private var details: String {
        if let warning = engine.warning { return warning }
        switch engine.permission {
        case .undecided: return "Tippe hier, um die iOS-Freigabe anzufordern."
        case .denied: return "Ohne Freigabe klingelt kein Wecker. In Einstellungen öffnen."
        case .allowed:
            return engine.capacityLimited
                ? "iOS konnte einige spätere Reservealarme nicht einplanen. Tippe zum erneuten Prüfen."
                : "Auch bei Lautlos und Fokus. Tippe zum Aktualisieren."
        }
    }
}
