import SwiftUI

struct PracticeView: View {
    @Environment(\.dismiss) private var dismiss
    let settings: PuzzleSettings
    @State private var passed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if passed {
                    VStack(spacing: 20) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 84)).foregroundStyle(Ink.mint)
                        Text("Hellwach!").font(.largeTitle.bold())
                        Text("Du hast alle Runden gelöst.").foregroundStyle(Ink.muted)
                        Button { passed = false } label: { ActionLabel(title: "Noch einmal", icon: "arrow.clockwise") }
                            .buttonStyle(PressStyle())
                        Button("Fertig") { dismiss() }.font(.headline).foregroundStyle(Ink.peach)
                    }
                    .padding(.top, 80).padding(.horizontal, 22)
                } else {
                    PuzzleBoard(settings: settings) { _ in passed = true }
                        .padding(.horizontal, 20).padding(.top, 24)
                }
            }
            .background(NightSky())
            .navigationTitle("Lautlose Übung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .sensoryFeedback(.success, trigger: passed) { !$0 && $1 }
    }
}

struct WakeView: View {
    @Environment(AlarmEngine.self) private var engine
    @Environment(\.scenePhase) private var phase
    let session: WakeSession
    let alarm: WakeAlarm
    let now: Date
    @State private var solveEarly = false
    @State private var busy = false
    @State private var failure: String?
    @State private var boardID = UUID()
    @State private var steps = StepTracker()

    private var event: Occurrence { session.occurrence }
    private var sleeping: Bool { session.snoozing(at: now) }
    private var nextSnooze: Date? { session.nextSnooze(minutes: alarm.snoozeMinutes, at: now) }
    private var shakeEnabled: Bool {
        phase == .active && alarm.options.shakeToSnooze && nextSnooze != nil && !busy
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 15) {
                    VStack(spacing: 3) {
                        Text(alarm.title)
                            .foregroundStyle(Ink.peach).font(.headline)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(ClockTime(now).description)
                            .font(.system(size: 52, weight: .semibold, design: .rounded)).monospacedDigit()
                        if now >= event.deadline {
                            Label("Verschlafzeit erreicht", systemImage: "lock.fill")
                                .font(.subheadline.bold()).foregroundStyle(Ink.coral)
                        } else {
                            Label("Verschlafzeit \(ClockTime(event.deadline).description)", systemImage: "shield.fill")
                                .font(.subheadline).foregroundStyle(Ink.muted)
                        }
                    }
                    if sleeping && !solveEarly, let until = session.quietUntil {
                        snoozeCountdown(until)
                    } else {
                        challenge
                        if let next = nextSnooze {
                            Button { submit(.snooze(event)) } label: {
                                ActionLabel(title: "Snooze bis \(ClockTime(next).description)", icon: "zzz", filled: false)
                            }
                            .buttonStyle(PressStyle())
                            .disabled(busy)
                            if alarm.options.shakeToSnooze {
                                Label("Oder schüttle dein iPhone kurz.", systemImage: "iphone.radiowaves.left.and.right")
                                    .font(.footnote.weight(.medium)).foregroundStyle(Ink.muted)
                            }
                        } else if sleeping {
                            Button("Zurück zum Countdown") { solveEarly = false }.foregroundStyle(Ink.peach)
                        } else {
                            Text(steps.issue == nil ? alarm.options.instruction : "Löse das Rätsel.")
                                .font(.footnote.weight(.medium)).foregroundStyle(Ink.muted)
                        }
                    }
                    if let message = AlarmAudio.shared.failure ?? engine.warning {
                        Text(message).font(.footnote).foregroundStyle(Ink.coral)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(minHeight: proxy.size.height)
            }
        }
        .background(NightSky())
        .background {
            if shakeEnabled {
                ShakeReceiver { submit(.snooze(event, source: .shake)) }
                    .frame(width: 0, height: 0)
            }
        }
        .interactiveDismissDisabled()
        .errorNotice($failure)
        .onChange(of: sleeping) { _, value in if value { solveEarly = false } }
        .onChange(of: phase, initial: true) { _, phase in
            guard phase == .active, alarm.options.method.usesSteps else { return }
            steps.watch(since: event.start) { total in
                if total >= alarm.options.goal.rawValue {
                    submit(.finish(event, .steps(StepReading(event: event, count: total))))
                }
            }
        }
        .onDisappear { steps.stop() }
    }

    @ViewBuilder private var challenge: some View {
        if alarm.options.method.usesSteps {
            if let issue = steps.issue {
                Text("\(issue.message) Löse stattdessen das Rätsel.")
                    .font(.footnote).foregroundStyle(Ink.peach)
            } else {
                StepMeter(count: steps.count, goal: alarm.options.goal.rawValue, large: alarm.options.method == .steps)
                if alarm.options.method == .either {
                    Text("Oder löse das Rätsel").font(.footnote).foregroundStyle(Ink.muted)
                }
            }
        }
        if alarm.options.method != .steps || steps.issue != nil {
            PuzzleBoard(settings: alarm.puzzle) { submit(.finish(event, .puzzle($0, fallback: steps.issue))) }
                .id(boardID)
                .disabled(busy)
        }
    }

    private func snoozeCountdown(_ until: Date) -> some View {
        let seconds = max(0, Int(ceil(until.timeIntervalSince(now))))
        return VStack(spacing: 18) {
            Image("Morgengrauen").resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 24))
            Text("Snooze bis \(ClockTime(until).description)").font(.title2.bold())
            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .font(.system(size: 68, weight: .medium, design: .rounded))
                .monospacedDigit().foregroundStyle(Ink.lavender)
            Button { solveEarly = true } label: {
                ActionLabel(title: alarm.options.method.usesSteps ? "Jetzt Aufgabe öffnen" : "Jetzt Rätsel lösen",
                            icon: alarm.options.method.usesSteps ? "figure.walk" : "puzzlepiece.fill")
            }
            .buttonStyle(PressStyle())
        }
        .padding(.top, 22)
    }

    private func submit(_ action: AlarmAction) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await engine.perform(action)
                if !engine.book.sessions.contains(where: { !$0.snoozing(at: .now) }) {
                    AlarmAudio.shared.ring(nil)
                }
                if case .finish = action { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            } catch {
                if case .finish = action { boardID = UUID() }
                failure = error.localizedDescription
            }
        }
    }
}

private struct PuzzleBoard: View {
    @State private var run: PuzzleRun
    @State private var mistakes = 0
    @State private var incorrect = false
    let complete: (PuzzleRun) -> Void

    init(settings: PuzzleSettings, complete: @escaping (PuzzleRun) -> Void) {
        _run = State(initialValue: PuzzleRun(settings: settings))
        self.complete = complete
    }

    private var puzzle: Puzzle { run.puzzle }
    private var pad: [String] {
        if puzzle.kind == .arithmetic { return Array(puzzle.keys.prefix(9)) + ["", "0", "⌫"] }
        return puzzle.keys
    }

    var body: some View {
        VStack(spacing: 15) {
            VStack(spacing: 10) {
                HStack {
                    Label(puzzle.kind.title, systemImage: puzzle.kind.symbol).foregroundStyle(Ink.peach)
                    Spacer()
                    Text("Runde \(run.round) von \(run.settings.rounds)").foregroundStyle(Ink.muted)
                }
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
                if puzzle.kind == .captcha {
                    Captcha(code: puzzle.prompt)
                } else {
                    Text(puzzle.prompt)
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 60)
                }
                if puzzle.kind != .order {
                    answer
                }
                Text(instruction)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(incorrect ? Ink.coral : Ink.muted)
                    .minimumScaleFactor(0.75).lineLimit(2)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            .padding(.horizontal, 18).padding(.vertical, 16)
            .panel()
            .overlay {
                RoundedRectangle(cornerRadius: 24).strokeBorder(incorrect ? Ink.coral : .clear, lineWidth: 1.5)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(pad, id: \.self) { key in
                    if key.isEmpty { Color.clear.frame(height: 1).accessibilityHidden(true) }
                    else { padKey(key) }
                }
            }
        }
        .sensoryFeedback(.error, trigger: mistakes)
        .sensoryFeedback(.success, trigger: run.round)
        .sensoryFeedback(.selection, trigger: run.input.count)
    }

    private var instruction: String {
        if incorrect { return "Noch nicht richtig. Versuch es erneut." }
        switch puzzle.kind {
        case .order: return "Tippe die Zahlen von klein nach groß."
        case .captcha: return "Gib den Code von links nach rechts ein."
        default: return "Gib das Ergebnis ein."
        }
    }

    private var answer: some View {
        HStack(spacing: 7) {
            ForEach(puzzle.solution.indices, id: \.self) { index in
                let value = run.input.indices.contains(index) ? run.input[index] : ""
                Text(value.isEmpty ? "–" : value)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(value.isEmpty ? Ink.muted : Ink.peach)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .frame(maxWidth: 29, minHeight: 41).background(Ink.night, in: RoundedRectangle(cornerRadius: 9))
            }
            if puzzle.kind == .captcha {
                Button { run.erase() } label: {
                    Image(systemName: "delete.left").frame(width: 38, height: 44)
                }.foregroundStyle(Ink.muted).accessibilityLabel("Letztes Zeichen löschen")
            }
        }
    }

    private func padKey(_ value: String) -> some View {
        let used = puzzle.kind == .order && run.input.contains(value)
        return Button {
            incorrect = false
            if value == "⌫" {
                run.erase()
                return
            }
            switch run.enter(value) {
            case .wrong:
                incorrect = true
                mistakes += 1
            case .solved: complete(run)
            default: break
            }
        } label: {
            Group {
                if value == "⌫" {
                    Image(systemName: "delete.left").font(.title2)
                } else if used {
                    Image(systemName: "checkmark").font(.title2.bold())
                } else {
                    Text(value).font(.system(.title, design: .rounded, weight: .semibold))
                }
            }
            .foregroundStyle(used ? Ink.mint : Color.white)
            .frame(maxWidth: .infinity, minHeight: 56)
            .panel(used ? Ink.mint.opacity(0.1) : Ink.raised, radius: 19)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(used || run.solved)
        .accessibilityLabel(value == "⌫" ? "Letzte Ziffer löschen" : value)
    }
}

private struct Captcha: View {
    let code: String

    var body: some View {
        HStack(spacing: 7) {
            ForEach(Array(code.enumerated()), id: \.offset) { index, character in
                let delta = Int(character.asciiValue ?? 0)
                Text(String(character))
                    .font(.system(size: 38, weight: .black, design: index.isMultiple(of: 2) ? .rounded : .serif))
                    .foregroundStyle([Ink.lavender, Ink.peach, Ink.mint][index % 3])
                    .rotationEffect(.degrees(Double(delta % 29 - 14)))
                    .offset(y: CGFloat(delta % 11 - 5))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, minHeight: 60)
        .overlay {
            Canvas { context, size in
                for index in 0..<3 {
                    let rise = Double(index) * 13
                    var path = Path()
                    path.move(to: CGPoint(x: 12, y: 17 + rise))
                    path.addCurve(to: CGPoint(x: size.width - 12, y: size.height - 18 - rise),
                                  control1: CGPoint(x: size.width * 0.3, y: size.height + 5),
                                  control2: CGPoint(x: size.width * 0.6, y: -7))
                    context.stroke(path, with: .color(Ink.muted.opacity(0.45)), lineWidth: 1.6)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Code \(code.map(String.init).joined(separator: ", "))")
    }
}
