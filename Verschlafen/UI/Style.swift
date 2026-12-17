import SwiftUI

enum Ink {
    static let night = Color("Night")
    static let panel = Color(red: 0.098, green: 0.126, blue: 0.211)
    static let raised = Color(red: 0.138, green: 0.17, blue: 0.267)
    static let hairline = Color.white.opacity(0.08)
    static let muted = Color(red: 0.69, green: 0.74, blue: 0.84)
    static let peach = Color.accentColor
    static let lavender = Color(red: 0.72, green: 0.69, blue: 1)
    static let mint = Color(red: 0.52, green: 0.86, blue: 0.79)
    static let coral = Color(red: 1, green: 0.53, blue: 0.48)
}

struct NightSky: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.077, green: 0.105, blue: 0.199), Ink.night, Ink.night],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

extension View {
    func panel(_ color: Color = Ink.panel, radius: CGFloat = 24) -> some View {
        background(color, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Ink.hairline, lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
    }

    func errorNotice(_ error: Binding<String?>, settings: Bool = false) -> some View {
        alert("Hinweis", isPresented: Binding(get: { error.wrappedValue != nil },
                                               set: { if !$0 { error.wrappedValue = nil } })) {
            if settings {
                Button("Einstellungen öffnen") { openSettings() }
            }
            Button("OK", role: .cancel) {}
        } message: { Text(error.wrappedValue ?? "") }
    }
}

@MainActor
func openSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

struct ActionLabel: View {
    let title: String
    let icon: String
    var filled = true

    var body: some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .foregroundStyle(filled ? Ink.night : Ink.peach)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(filled ? Ink.peach : Ink.peach.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
    }
}

struct SaveButton: View {
    let label: String
    let saving: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if saving {
                    ProgressView().tint(Ink.night)
                } else {
                    Image(systemName: "checkmark")
                        .font(.system(size: 19, weight: .bold)).foregroundStyle(Ink.night)
                }
            }
            .frame(width: 44, height: 44)
            .background(Ink.peach, in: Circle())
        }
        .accessibilityLabel(saving ? "Wird gespeichert" : label)
        .buttonStyle(PressStyle())
        .disabled(saving)
    }
}

struct PageHeading: View {
    let title: String
    var subtitle: String?
    var addTitle: String?
    var add: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Ink.muted)
                }
                Text(title)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if let add, let addTitle {
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.system(size: 23, weight: .semibold, design: .rounded))
                        .foregroundStyle(Ink.night)
                        .frame(width: 48, height: 48)
                        .background(Ink.peach, in: Circle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(addTitle)
            }
        }
        .padding(.top, 12)
    }
}

struct SectionHeading: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(.title3, design: .rounded, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if let detail { Text(detail).font(.subheadline).foregroundStyle(Ink.muted) }
        }
        .padding(.horizontal, 2)
    }
}

struct SymbolTile: View {
    let name: String
    var color = Ink.peach
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.34))
            .accessibilityHidden(true)
    }
}

enum German {
    static let locale = Locale(identifier: "de_DE")

    static func day(_ date: Date, year: Bool = false) -> String {
        if year {
            return date.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
        }
        return date.formatted(.dateTime.day().month(.wide).locale(locale))
    }

    static func weekday(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).locale(locale))
    }

    static func relativeDay(_ date: Date, now: Date) -> String {
        let calendar = Calendar.localGregorian
        let dateDay = Day(date, in: calendar)
        let today = Day(now, in: calendar)
        if dateDay == today { return "Heute" }
        if dateDay == today.adding(1, in: calendar) { return "Morgen" }
        if dateDay < today.adding(7, in: calendar) { return weekday(date) }
        return day(date)
    }

    static func duration(to target: Date, now: Date) -> String {
        let minutes = max(1, Int(ceil(target.timeIntervalSince(now) / 60)))
        if minutes >= 24 * 60 {
            let days = minutes / 1440, hours = minutes % 1440 / 60
            let dayPart = days == 1 ? "1 Tag" : "\(days) Tagen"
            return hours == 0 ? "in \(dayPart)" : "in \(dayPart) \(hours) Std."
        }
        if minutes < 60 { return "in \(minutes) Min." }
        let hours = minutes / 60
        return minutes % 60 == 0 ? "in \(hours) Std." : "in \(hours) Std. \(minutes % 60) Min."
    }
}
