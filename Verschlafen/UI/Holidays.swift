import SwiftUI

struct Holidays: View {
    @Environment(AlarmEngine.self) private var engine
    @State private var draft: Holiday?

    private var periods: [Holiday] { engine.book.holidays }
    private var upcoming: [Holiday] { periods.filter { $0.last >= Day(.now) } }
    private var past: [Holiday] { periods.filter { $0.last < Day(.now) }.reversed() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeading(title: "Urlaub", subtitle: "Auszeit planen", addTitle: "Urlaub hinzufügen", add: create)
                VStack(alignment: .leading, spacing: 15) {
                    SymbolTile(name: "beach.umbrella.fill", color: Ink.mint, size: 54)
                    Text(upcoming.isEmpty ? "Zeit zum Ausschlafen" : "Deine Auszeiten")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                    Text("Lege in jedem wiederkehrenden Wecker fest, ob er im Urlaub pausiert, weiterklingelt oder nur an Urlaubstagen weckt.")
                        .font(.subheadline)
                        .foregroundStyle(Ink.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if upcoming.isEmpty {
                        Button(action: create) { ActionLabel(title: "Urlaub eintragen", icon: "plus") }
                            .buttonStyle(PressStyle())
                    }
                }
                .padding(20)
                .panel()
                if !upcoming.isEmpty { section("Aktuell & geplant", periods: upcoming) }
                if !past.isEmpty { section("Vergangen", periods: past) }
                let repeating = engine.book.alarms.filter { !$0.isOnce }
                if !repeating.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeading(title: "Regeln deiner Wecker")
                        VStack(spacing: 0) {
                            ForEach(repeating) { alarm in
                                HStack(spacing: 10) {
                                    Text(alarm.time.description).font(.headline.monospacedDigit())
                                    Text(alarm.title).lineLimit(1)
                                    Spacer()
                                    Text(alarm.holidayRule.title).font(.footnote.weight(.medium))
                                        .foregroundStyle(Ink.mint).multilineTextAlignment(.trailing)
                                }
                                .padding(.vertical, 16)
                                if alarm != repeating.last { Divider() }
                            }
                        }
                        .padding(.horizontal, 16).panel()
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(NightSky())
        .sheet(item: $draft) { period in HolidayEditor(value: period) }
    }

    private func section(_ title: String, periods: [Holiday]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: title)
            ForEach(periods) { period in
                Button { draft = period } label: {
                    HStack(spacing: 13) {
                        SymbolTile(name: "calendar", color: period.contains(Day(.now)) ? Ink.mint : Ink.lavender)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(period.title).font(.headline).lineLimit(1)
                                if period.contains(Day(.now)) {
                                    Text("Jetzt").font(.caption.bold()).foregroundStyle(Ink.mint)
                                }
                            }
                            Text(range(period)).font(.subheadline).foregroundStyle(Ink.muted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Ink.muted).font(.footnote.bold())
                    }
                    .padding(16).panel()
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    private func range(_ period: Holiday) -> String {
        if period.first == period.last { return German.day(period.first.date(), year: true) }
        let start = German.day(period.first.date(), year: period.first.year != period.last.year)
        return "\(start) – \(German.day(period.last.date(), year: true))"
    }

    private func create() {
        let start = Day(.now)
        draft = Holiday(first: start, last: start.adding(6))
    }
}

private struct HolidayEditor: View {
    @Environment(AlarmEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State var value: Holiday
    @State private var saving = false
    @State private var deleting = false
    @State private var error: String?

    private var isNew: Bool { !engine.book.holidays.contains(where: { $0.id == value.id }) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 15) {
                        TextField("Name, z. B. Winterpause", text: $value.name)
                            .onChange(of: value.name) { _, text in value.name = String(text.prefix(40)) }
                        Divider()
                        DatePicker("Erster Tag", selection: Binding(
                            get: { value.first.date() }, set: {
                                value.first = Day($0)
                                value.last = max(value.last, value.first)
                            }
                        ), displayedComponents: .date)
                        Divider()
                        DatePicker("Letzter Tag", selection: Binding(
                            get: { value.last.date() }, set: { value.last = Day($0) }
                        ), in: Calendar.localGregorian.startOfDay(for: value.first.date())..., displayedComponents: .date)
                    }
                    .padding(18).panel()
                    Label("Beide Tage zählen zum Urlaub. Danach gilt automatisch wieder dein normaler Wochenplan.",
                          systemImage: "calendar.badge.checkmark")
                        .font(.subheadline).foregroundStyle(Ink.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if !isNew {
                        Button("Urlaub löschen", systemImage: "trash", role: .destructive) { deleting = true }
                            .frame(minHeight: 44)
                    }
                }
                .padding(18)
            }
            .background(Ink.night)
            .navigationTitle(isNew ? "Neuer Urlaub" : "Urlaub bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", systemImage: "xmark") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    SaveButton(label: "Urlaub speichern", saving: saving) { submit(.saveHoliday(value)) }
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .interactiveDismissDisabled(saving)
        .presentationDetents([.medium, .large])
        .confirmationDialog("Urlaub löschen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { submit(.removeHoliday(value.id)) }
        }
        .errorNotice($error)
    }

    private func submit(_ action: AlarmAction) {
        guard !saving else { return }
        saving = true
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
