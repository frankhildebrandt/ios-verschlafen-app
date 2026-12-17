import SwiftUI

struct AlarmSoundOptions: View {
    @Binding var selection: AlarmSound
    @Binding var songLength: SongLength
    let snoozeWindow: Int

    private var playbackHint: String {
        if songLength == .excerpt {
            return "Auf dem Sperrbildschirm spielt der kurze Ausschnitt. In der Weckansicht hörst du den ganzen Song."
        }
        if snoozeWindow > 0 && TimeInterval(snoozeWindow * 60) < AlarmSound.songDuration {
            return "Deine Verschlafzeit liegt vor dem Ende des Songs. Dann klingelt der Wecker erneut und Snooze ist gesperrt."
        }
        return "iOS erhält den ganzen Song. Falls iOS ihn kürzt, kannst du hier den Ausschnitt wählen."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: "Weckton")
            choices(AlarmSound.allCases.filter { !$0.isSong })
            SectionHeading(title: "Wecksongs", detail: "Je 6 Min.").padding(.top, 8)
            choices(AlarmSound.allCases.filter(\.isSong))
            if selection.isSong {
                HStack {
                    Label("Sperrbildschirm", systemImage: "lock.fill").font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                    Picker("Sperrbildschirm", selection: $songLength) {
                        Text("Ganzer Song").tag(SongLength.full)
                        Text("Ausschnitt").tag(SongLength.excerpt)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                .padding(.horizontal, 4)
                Text(playbackHint)
                    .font(.footnote).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            if let failure = AlarmAudio.shared.failure {
                Text(failure).font(.footnote).foregroundStyle(Ink.coral)
            }
        }
        .onDisappear { AlarmAudio.shared.stopPreview() }
    }

    private func choices(_ sounds: [AlarmSound]) -> some View {
        VStack(spacing: 0) {
            ForEach(sounds, id: \.self) { sound in
                HStack(spacing: 8) {
                    Button {
                        selection = sound
                        if AlarmAudio.shared.preview != sound { AlarmAudio.shared.stopPreview() }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: selection == sound ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selection == sound ? Ink.peach : Ink.muted)
                            if sound.isSong { SongArt(sound: sound) }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sound.title).font(sound.isSong ? .headline : .body)
                                if let mood = sound.mood {
                                    Text(mood).font(.caption).foregroundStyle(Ink.muted)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: sound.isSong ? 68 : 54)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == sound ? .isSelected : [])
                    PreviewButton(sound: sound)
                }
                if sound.isSong, AlarmAudio.shared.preview == sound {
                    SongPosition(sound: sound)
                }
                if sound != sounds.last { Divider() }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .panel()
    }
}

private extension AlarmSound {
    var mood: String? {
        switch self {
        case .apricotSky: "Sanft · Akustik-Pop"
        case .openWindow: "Beschwingt · Soul-Pop"
        case .outOfBed: "Energisch · Funk-Pop"
        default: nil
        }
    }
}

private struct SongArt: View {
    let sound: AlarmSound

    private var theme: (icon: String, sky: Color, glow: Color) {
        switch sound {
        case .apricotSky: ("sun.horizon.fill", .indigo, Ink.peach)
        case .openWindow: ("wind", .teal, Ink.mint)
        default: ("bolt.fill", .pink, .orange)
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [theme.sky, theme.glow], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.18)).offset(x: 12, y: 13)
            Image(systemName: theme.icon)
                .font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                .shadow(color: theme.sky.opacity(0.6), radius: 2, y: 1)
        }
        .frame(width: 42, height: 42)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct PreviewButton: View {
    let sound: AlarmSound
    private var playing: Bool { AlarmAudio.shared.preview == sound }

    var body: some View {
        Button { AlarmAudio.shared.listen(sound) } label: {
            Image(systemName: playing ? "stop.fill" : "play.fill")
                .font(.body.weight(.bold)).frame(width: 44, height: 44)
                .foregroundStyle(Ink.peach)
                .background(playing ? Ink.peach.opacity(0.14) : Color.clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(playing ? "Vorschau stoppen" : "\(sound.title) anhören")
    }
}

/// A preview can be scrubbed without affecting a live alarm or changing its
/// selected tone. When the sheet disappears, the audio session is released.
private struct SongPosition: View {
    let sound: AlarmSound
    @State private var dragging: TimeInterval?

    private func label(_ time: TimeInterval) -> String {
        let seconds = Int(time.rounded(.down))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var body: some View {
        let audio = AlarmAudio.shared
        Picker("Vorhören", selection: Binding(get: { audio.previewPart }, set: { part in
            dragging = nil
            audio.changePart(part, for: sound)
        })) {
            Text("Ganzer Song").tag(SongLength.full)
            Text("Ausschnitt").tag(SongLength.excerpt)
        }
        .pickerStyle(.segmented)
        .padding(.top, 2)
        .padding(.bottom, 4)
        TimelineView(.periodic(from: .now, by: 0.3)) { _ in
            let length = max(1, audio.previewDuration)
            let current = min(length, dragging ?? audio.previewPosition)
            HStack(spacing: 10) {
                Text(label(current))
                Slider(value: Binding(get: { current }, set: { newValue in
                    if dragging == nil { audio.seekPreview(sound, to: newValue) }
                    else { dragging = newValue }
                }), in: 0...length) { editing in
                    if editing {
                        dragging = current
                    } else if let value = dragging {
                        dragging = nil
                        audio.seekPreview(sound, to: value)
                    }
                }
                .tint(Ink.peach)
                .accessibilityLabel("Position in \(sound.title)")
                .accessibilityValue("\(label(current)) von \(label(length.rounded()))")
                Text(label(length.rounded()))
            }
            .font(.caption.monospacedDigit()).foregroundStyle(Ink.muted)
            .padding(.bottom, 8)
        }
    }
}
