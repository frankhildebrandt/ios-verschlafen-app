import SwiftUI

struct AlarmEditor: View {
    @Environment(AlarmEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var alarm: WakeAlarm
    @State private var editingLimit = false
    @State private var dateChosen = false
    @State private var saving = false
    @State private var deleting = false
    @State private var error: String?
    @State private var testing = false
    @FocusState private var writingName: Bool

    init(initial: WakeAlarm) {
        var initial = initial
        if initial.isOnce {
            let next = initial.nextSingleDay(after: .now)
            initial.singleDay = max(initial.singleDay ?? next, next)
            _dateChosen = State(initialValue: initial.singleDay != next)
        }
        _alarm = State(initialValue: initial)
    }

    private var isNew: Bool { engine.book.alarm(alarm.id) == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    timePanel
                    namePanel
                    RepeatPanel(alarm: $alarm, dateChosen: $dateChosen)
                    MovementOptions(options: $alarm.options,
                                    snoozeAllowed: alarm.snoozeMinutes > 0 && alarm.snoozeWindow > 0)
                    PuzzleOptions(settings: $alarm.puzzle) {
                        AlarmAudio.shared.stopPreview()
                        testing = true
                    }
                    AlarmSoundOptions(selection: $alarm.sound, songLength: $alarm.songLength,
                                      snoozeWindow: alarm.snoozeWindow)
                    if !isNew {
                        Toggle("Wecker aktiv", isOn: $alarm.enabled).tint(Ink.peach)
                            .padding(17).panel()
                        Button("Wecker löschen", systemImage: "trash", role: .destructive) { deleting = true }
                            .frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .background(Ink.night)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Neuer Wecker" : "Wecker bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", systemImage: "xmark") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    SaveButton(label: "Wecker speichern", saving: saving) { save(.saveAlarm(alarm)) }
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") { writingName = false }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .confirmationDialog("Wecker endgültig löschen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { save(.removeAlarm(alarm.id)) }
        }
        .errorNotice($error, settings: engine.permission == .denied)
        .fullScreenCover(isPresented: $testing) {
            PracticeView(settings: alarm.puzzle)
        }
    }

    private var timePanel: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                timeTab("Weckzeit", value: alarm.time, icon: "alarm.fill", limit: false)
                timeTab("Verschlafzeit", value: alarm.limit, icon: "shield.fill", limit: true)
            }
            DatePicker(editingLimit ? "Verschlafzeit" : "Weckzeit", selection: timeSelection,
                       displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.wheel)
                .environment(\.locale, German.locale)
                .frame(maxWidth: .infinity)
                .frame(height: 154)
                .clipped()
                .mask {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.14),
                        .init(color: .black, location: 0.86), .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .id(editingLimit)
            Divider()
            HStack {
                Label("Snooze", systemImage: "zzz").font(.body.weight(.medium))
                Spacer()
                Picker("Snooze-Dauer", selection: $alarm.snoozeMinutes) {
                    Text("Aus").tag(0)
                    ForEach([1, 2, 3, 5, 7, 9, 10, 15, 20, 30], id: \.self) { minute in
                        Text("\(minute) Min.").tag(minute)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            .padding(.horizontal, 4)
            Label(snoozeInfo, systemImage: "lock.fill")
                .font(.footnote.weight(.medium))
                .foregroundStyle(alarm.limit < alarm.time ? Ink.peach : Ink.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .padding(15)
        .panel()
    }

    private func timeTab(_ title: String, value: ClockTime, icon: String, limit: Bool) -> some View {
        let selected = editingLimit == limit
        return Button {
            writingName = false
            editingLimit = limit
        } label: {
            VStack(spacing: 4) {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? Ink.peach : Ink.muted)
                Text(value.description)
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, minHeight: 74)
            .padding(.vertical, 4)
            .background(selected ? Ink.peach.opacity(0.115) : Ink.raised, in: RoundedRectangle(cornerRadius: 17))
            .overlay {
                RoundedRectangle(cornerRadius: 17).strokeBorder(selected ? Ink.peach : .clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var timeSelection: Binding<Date> {
        Binding {
            // Fixed winter day keeps the picker independent of today's DST transition.
            (editingLimit ? alarm.limit : alarm.time).on(Day(Date(timeIntervalSinceReferenceDate: 0)))
        } set: { date in
            let time = ClockTime(date)
            if editingLimit {
                alarm.limit = time
            } else {
                alarm.limit = time.adding(minutes: alarm.snoozeWindow)
                alarm.time = time
                if alarm.isOnce && !dateChosen {
                    alarm.singleDay = alarm.nextSingleDay(after: .now)
                }
            }
        }
    }

    private var snoozeInfo: String {
        if alarm.snoozeMinutes == 0 || alarm.limit == alarm.time {
            return "Kein Snooze. Nach „Stopp“ klingelt es direkt wieder. \(alarm.options.instruction)"
        }
        let suffix = alarm.limit < alarm.time ? " am Folgetag" : ""
        return "„Stopp“ startet Snooze bis spätestens \(alarm.limit)\(suffix). Danach klingelt es direkt wieder. \(alarm.options.instruction)"
    }

    private var namePanel: some View {
        HStack(spacing: 12) {
            Image(systemName: "pencil").foregroundStyle(Ink.muted)
            TextField("Name des Weckers", text: $alarm.name, prompt: Text("Name des Weckers").foregroundStyle(Ink.muted))
                .focused($writingName)
                .submitLabel(.done)
                .onChange(of: alarm.name) { _, value in alarm.name = String(value.prefix(40)) }
            if !alarm.name.isEmpty {
                Button("Leeren", systemImage: "xmark.circle.fill") { alarm.name = "" }
                    .labelStyle(.iconOnly).foregroundStyle(Ink.muted)
            }
        }
        .padding(18)
        .panel(radius: 20)
    }

    private func save(_ action: AlarmAction) {
        guard !saving else { return }
        saving = true
        AlarmAudio.shared.stopPreview()
        Task {
            defer { saving = false }
            do {
                try await engine.perform(action)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct RepeatPanel: View {
    @Binding var alarm: WakeAlarm
    @Binding var dateChosen: Bool
    @Environment(AlarmEngine.self) private var engine
    private let presets: [(String, Set<Weekday>)] = [
        ("Einmal", []), ("Mo – Fr", Weekday.weekdays), ("Sa + So", Weekday.weekend), ("Täglich", Weekday.everyDay)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeading(title: "Wiederholung")
            VStack(spacing: 14) {
                HStack(spacing: 5) {
                    ForEach(presets, id: \.0) { title, value in
                        Button { select(value) } label: {
                            Text(title)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .foregroundStyle(alarm.weekdays == value ? Ink.night : Ink.muted)
                                .background(alarm.weekdays == value ? Ink.peach : Ink.raised, in: Capsule())
                        }
                        .accessibilityAddTraits(value == alarm.weekdays ? .isSelected : [])
                    }
                }
                HStack(spacing: 5) {
                    ForEach(Weekday.allCases, id: \.self) { day in
                        let picked = alarm.weekdays.contains(day)
                        Button { select(alarm.weekdays.symmetricDifference([day])) } label: {
                            Text(day.shortName)
                                .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(picked ? Ink.peach : Ink.muted)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(picked ? Ink.peach.opacity(0.16) : Ink.raised, in: Circle())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(day.name)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                Divider()
                if alarm.isOnce {
                    DatePicker("Datum", selection: Binding(
                        get: { (alarm.singleDay ?? alarm.nextSingleDay(after: .now)).date() },
                        set: {
                            dateChosen = true
                            alarm.singleDay = Day($0)
                        }
                    ), in: Calendar.localGregorian.startOfDay(for: .now)..., displayedComponents: .date)
                    Text("Einmalige Wecker klingeln auch im Urlaub.")
                        .font(.footnote).foregroundStyle(Ink.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "beach.umbrella.fill").foregroundStyle(Ink.mint)
                        Text("Urlaub")
                        Spacer(minLength: 0)
                        Picker("Urlaubsregel", selection: $alarm.holidayRule) {
                            ForEach(HolidayRule.allCases, id: \.self) { rule in
                                Text(rule == .pause ? "Pausieren" : rule == .always ? "Weiterklingeln" : "Nur im Urlaub").tag(rule)
                            }
                        }
                        .pickerStyle(.menu).labelsHidden().font(.subheadline)
                    }
                    if alarm.holidayRule == .only, !hasHolidayDay {
                        Text("Kein passender Urlaubstag eingetragen. Dieser Wecker wartet auf einen Urlaubszeitraum.")
                            .font(.footnote).foregroundStyle(Ink.peach)
                    }
                }
            }
            .padding(14).panel()
        }
    }

    private var hasHolidayDay: Bool {
        var candidate = alarm
        candidate.enabled = true
        return !CalendarRules(holidays: engine.book.holidays).upcoming(candidate, after: .now).isEmpty
    }

    private func select(_ days: Set<Weekday>) {
        alarm.weekdays = days
        if days.isEmpty && !dateChosen { alarm.singleDay = alarm.nextSingleDay(after: .now) }
    }
}

struct PuzzleOptions: View {
    @Binding var settings: PuzzleSettings
    let practice: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeading(title: "Weckrätsel")
            VStack(spacing: 13) {
                HStack(spacing: 10) {
                    Label("Rätsel", systemImage: settings.kind.symbol)
                    Spacer()
                    Picker("Rätseltyp", selection: $settings.kind) {
                        ForEach(PuzzleKind.allCases, id: \.self) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                Picker("Schwierigkeit", selection: $settings.difficulty) {
                    ForEach(Difficulty.allCases, id: \.self) { level in Text(level.title).tag(level) }
                }
                .pickerStyle(.segmented)
                Stepper(value: $settings.rounds, in: 1...5) {
                    Text(settings.rounds == 1 ? "1 Runde" : "\(settings.rounds) Runden")
                }
                Button(action: practice) { ActionLabel(title: "Rätsel ausprobieren", icon: "play.fill", filled: false) }
                    .buttonStyle(PressStyle())
            }
            .padding(16).panel()
        }
    }
}
