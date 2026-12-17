import SwiftUI

/// The defaults affect new alarms and the test alarm. Existing alarms always
/// carry their own settings so changing the defaults cannot weaken their guard.
struct WakeDefaults: DynamicProperty {
    @AppStorage("defaultWakeMethod") private var method = WakeMethod.puzzle
    @AppStorage("defaultShakeToSnooze") private var shake = false
    @AppStorage("defaultWakeSteps") private var goal = StepGoal.hundred

    var value: WakeOptions {
        WakeOptions(method: method, shakeToSnooze: shake, goal: goal)
    }

    var binding: Binding<WakeOptions> {
        Binding(get: { value }, set: {
            method = $0.method
            shake = $0.shakeToSnooze
            goal = $0.goal
        })
    }
}

struct MovementOptions: View {
    @Binding var options: WakeOptions
    var snoozeAllowed = true
    var title = "Verschlafschutz"
    @Environment(\.scenePhase) private var phase
    @State private var access = StepAccess.current
    @State private var shakeAccess = ShakeAccess.current
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeading(title: title)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Ausschalten", systemImage: "lock.open.fill")
                    Spacer(minLength: 0)
                    Picker("Ausschalten mit", selection: $options.method) {
                        ForEach(WakeMethod.allCases, id: \.self) { method in
                            Text(method.title).tag(method)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize(horizontal: true, vertical: true)
                }
                .font(.body)
                .lineLimit(1).minimumScaleFactor(0.78)
                if options.method.usesSteps {
                    HStack {
                        Label("Schrittziel", systemImage: "figure.walk")
                        Spacer()
                        Picker("Schrittziel", selection: $options.goal) {
                            ForEach(StepGoal.allCases, id: \.self) { goal in
                                Text("\(goal.rawValue) Schritte").tag(goal)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    .font(.body)
                    if let issue = access.issue {
                        Text("\(issue.message) Zum Ausschalten gilt das Rätsel.")
                            .foregroundStyle(Ink.peach)
                        if access == .denied {
                            Button("Einstellungen öffnen") { openSettings() }.font(.subheadline.bold())
                        }
                    } else {
                        Text("Die Schritte zählen ab dem ersten Klingeln. Trage das iPhone beim Gehen bei dir.")
                            .foregroundStyle(Ink.muted)
                    }
                }
                Divider()
                Toggle(isOn: $options.shakeToSnooze) {
                    Label("Schütteln für Snooze", systemImage: "iphone.radiowaves.left.and.right")
                }
                .font(.body)
                .tint(Ink.peach)
                .disabled(!snoozeAllowed)
                if !snoozeAllowed {
                    Text("Schütteln ist ohne Snooze-Zeit deaktiviert.").foregroundStyle(Ink.muted)
                } else if options.shakeToSnooze {
                    if shakeAccess == .denied || shakeAccess == .restricted {
                        Text("Ohne Zugriff auf Bewegungsdaten kannst du nur in der geöffneten Weckansicht schütteln.")
                            .foregroundStyle(Ink.peach)
                        if shakeAccess == .denied && !(options.method.usesSteps && access == .denied) {
                            Button("Einstellungen öffnen") { openSettings() }.font(.subheadline.bold())
                        }
                    } else if shakeAccess == .unknown {
                        Button("Bewegung für den Sperrbildschirm erlauben") {
                            Task { shakeAccess = await ShakeAccess.requestIfNeeded() }
                        }
                        .font(.subheadline.bold()).foregroundStyle(Ink.peach)
                    } else {
                        Text("Schüttle dein iPhone zwei- bis dreimal. Wenn iOS die App pausiert, nutze für Snooze einfach „Stopp“ auf dem Sperrbildschirm.")
                            .foregroundStyle(Ink.muted)
                    }
                }
                if options.method.usesSteps || (options.shakeToSnooze && snoozeAllowed) {
                    Button { testing = true } label: {
                        ActionLabel(title: "Bewegung testen", icon: "waveform.path.ecg", filled: false)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16).panel()
        }
        .task(id: options.method) {
            if options.method.usesSteps { access = await StepAccess.requestIfNeeded() }
        }
        .task(id: options.shakeToSnooze && snoozeAllowed) {
            if options.shakeToSnooze && snoozeAllowed {
                shakeAccess = await ShakeAccess.requestIfNeeded()
            }
        }
        .onChange(of: phase) { _, phase in
            if phase == .active {
                access = StepAccess.current
                shakeAccess = ShakeAccess.current
            }
        }
        .sheet(isPresented: $testing) {
            MovementTrial(options: options, shake: options.shakeToSnooze && snoozeAllowed)
                .presentationDetents([.medium, .large])
        }
    }
}

private struct MovementTrial: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var start = Date()
    @State private var steps = StepTracker()
    @State private var detected = false
    @State private var expired = false
    @State private var systemGestureOnly = false
    let options: WakeOptions
    let shake: Bool

    private var testing: Bool { shake && phase == .active && !detected && !expired }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if shake {
                        Image(systemName: detected ? "checkmark.circle.fill" : "iphone.radiowaves.left.and.right")
                            .font(.system(size: 48, weight: .medium))
                            .foregroundStyle(detected ? Ink.mint : Ink.peach)
                            .padding(.top, 6)
                        Text(detected ? "Schütteln erkannt!" : expired ? "Test pausiert" : "Schüttle dein iPhone zwei- bis dreimal")
                            .font(.title3.bold())
                        if systemGestureOnly {
                            Text("Hier lässt sich nur die Geste bei geöffneter App testen.")
                                .font(.footnote).foregroundStyle(Ink.muted)
                        } else {
                            Text("Der Test nutzt dieselbe Erkennung wie bei gesperrtem Display. Ob iOS die Bewegung dann meldet, kannst du mit „Echten Wecker testen“ prüfen.")
                                .font(.footnote).foregroundStyle(Ink.muted)
                        }
                        if detected || expired {
                            Button("Noch einmal") { detected = false; expired = false }
                                .font(.headline).foregroundStyle(Ink.peach)
                        }
                    }
                    if options.method.usesSteps {
                        if let issue = steps.issue {
                            Text(issue.message).foregroundStyle(Ink.peach)
                        } else {
                            StepMeter(count: steps.count, goal: options.goal.rawValue)
                        }
                    }
                    Text("Dieser Test bleibt lautlos und ändert deine Wecker nicht.")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
                .multilineTextAlignment(.center)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(NightSky())
            .background {
                if testing && systemGestureOnly { ShakeReceiver { detected = true }.frame(width: 0, height: 0) }
            }
            .navigationTitle("Bewegung testen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
        .task(id: testing) {
            guard testing, !systemGestureOnly else { return }
            let end = Date.now.addingTimeInterval(30)
            let success = await ShakeSensor.shared.wait(until: end)
            guard !Task.isCancelled else { return }
            if success { detected = true }
            else if Date.now >= end { expired = true }
            else { systemGestureOnly = true }
        }
        .onAppear { if options.method.usesSteps { steps.watch(since: start) } }
        .onDisappear { steps.stop() }
        .sensoryFeedback(.success, trigger: detected) { !$0 && $1 }
    }
}

struct StepMeter: View {
    let count: Int
    let goal: Int
    var large = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var progress: Double { min(1, Double(count) / Double(goal)) }

    var body: some View {
        VStack(spacing: 12) {
            if large {
                ZStack {
                    Circle().stroke(Ink.raised, lineWidth: 13)
                    Circle().trim(from: 0, to: progress)
                        .stroke(Ink.mint, style: StrokeStyle(lineWidth: 13, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 4) {
                        Image(systemName: "figure.walk").font(.title).foregroundStyle(Ink.mint)
                        Text("\(min(count, goal))")
                            .font(.system(size: 60, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("von \(goal) Schritten").foregroundStyle(Ink.muted).font(.subheadline)
                    }
                }
                .frame(width: 212, height: 212).padding(.vertical, 16)
                Text("Nimm dein iPhone mit und geh los.")
                    .font(.headline).multilineTextAlignment(.center)
            } else {
                Label("\(min(count, goal)) von \(goal) Schritten", systemImage: "figure.walk")
                    .font(.headline).foregroundStyle(Ink.mint)
                ProgressView(value: progress).tint(Ink.mint)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schrittziel")
        .accessibilityValue("\(count) von \(goal) Schritten")
    }
}
