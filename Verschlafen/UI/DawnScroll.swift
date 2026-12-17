import SwiftUI

/// The text and controls scroll normally. The two illustrations have their own
/// depth, with a little extra sky on pull-down and no separate header surface.
struct DawnScroll<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type
    @State private var scrollY: CGFloat = 0

    @ViewBuilder let content: Content

    var body: some View {
        ScrollView { content }
            .scrollBounceBehavior(.always, axes: .vertical)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 14)
                    Color.black
                }
                .ignoresSafeArea(.container, edges: .bottom)
            }
            .onScrollGeometryChange(for: CGFloat.self) { scroll in
                // Normalize the navigation/status-bar inset so the resting offset is 0.
                let y = scroll.contentOffset.y + scroll.contentInsets.top
                return min(520, max(-220, y))
            } action: { _, y in
                scrollY = y
            }
            .background {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let travel = DawnMotion(scroll: scrollY, reduceMotion: reduceMotion)
                    ZStack(alignment: .topTrailing) {
                        Ink.night
                        Image(decorative: "Alpennacht")
                            .resizable()
                            .scaledToFit()
                            .frame(width: width)
                            .overlay {
                                LinearGradient(
                                    stops: [.init(color: Ink.night.opacity(0.5), location: 0),
                                            .init(color: Ink.night.opacity(0.25), location: 0.38),
                                            .init(color: .clear, location: 0.7)],
                                    startPoint: .leading, endPoint: .trailing
                                )
                            }
                            .mask {
                                LinearGradient(stops: [
                                    .init(color: .black, location: 0.72),
                                    .init(color: .black.opacity(0.75), location: 0.82),
                                    .init(color: .clear, location: 1)
                                ], startPoint: .top, endPoint: .bottom)
                            }
                            .scaleEffect(travel.skyScale, anchor: .top)
                            .offset(y: travel.skyOffset)
                            .opacity(travel.skyOpacity)

                        Image(decorative: "Schlummereule")
                            .resizable()
                            .scaledToFit()
                            .frame(width: width * 0.50)
                            .offset(x: 1, y: width * 0.42 + travel.owlOffset)
                            .opacity(travel.owlOpacity * (type.isAccessibilitySize ? 0.28 : 1))
                    }
                    .frame(width: width, height: proxy.size.height, alignment: .topTrailing)
                    .clipped()
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            }
    }
}

struct DawnMotion {
    let scroll: CGFloat
    let reduceMotion: Bool

    var skyOffset: CGFloat { reduceMotion ? 0 : -max(0, scroll) * 0.42 }
    var owlOffset: CGFloat { reduceMotion ? 0 : -scroll * 0.70 }
    var skyScale: CGFloat { reduceMotion ? 1 : 1 + max(0, -scroll) / 1400 }
    // Dim the illustration as the list crosses the horizon, even with no motion.
    var skyOpacity: Double { 1 - min(1, max(0, scroll - 20) / 285) * 0.9 }
    var owlOpacity: Double {
        let start: CGFloat = reduceMotion ? 0 : 78
        let travel: CGFloat = reduceMotion ? 86 : 162
        return 1 - min(1, max(0, scroll - start) / travel)
    }
}
