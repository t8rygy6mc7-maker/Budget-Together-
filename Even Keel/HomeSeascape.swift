import SwiftUI

enum HomeColors {
    static let paper = Color(dark: "0D1C20", light: "FCF8EF")
    static let ink = Color(dark: "FFF5DB", light: "043C30")
    static let action = Color(dark: "80E5C6", light: "006E5D")
    static let secondary = Color(dark: "B3C8C7", light: "50606A")
    static let mint = Color(hex: "89F2BC")
}

enum HomeLight: Equatable {
    case sunrise, day, sunset, moonlight

    init(hour: Int) {
        switch hour {
        case 5..<11: self = .sunrise
        case 11..<17: self = .day
        case 17..<20: self = .sunset
        default: self = .moonlight
        }
    }

    var sea: Color {
        self == .moonlight ? Color(hex: "00191F") : Color(hex: "004537")
    }
}

/// Only this illustration needs a frame clock. The labels and the ledger
/// observe the model normally, even while the water is moving.
struct CoastalScene: View {
    enum Subject {
        case boat(size: CGFloat)
        case lighthouse(width: CGFloat)
        case telescope(width: CGFloat)
        case logbook(width: CGFloat, motion: LogbookMotion)
    }

    let light: HomeLight
    let artHeight: CGFloat
    let subject: Subject
    let isVisible: Bool
    /// Side room a caller has already drawn the scene out into (a list row
    /// can't use ignoresSafeArea), on top of what the scene finds itself.
    var drawnOut = EdgeInsets()

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    private var night: Bool { light == .moonlight }
    private var sky: Color {
        if scheme == .dark { return Color(hex: "081E2B") }
        switch light {
        case .sunrise: return Color(hex: "FFEED9")
        case .day: return Color(hex: "D3F1F3")
        case .sunset: return Color(hex: "FFDABD")
        case .moonlight: return Color(hex: "C7E1ED")
        }
    }

    private var mist: (high: Double, low: Double) {
        switch (light, scheme) {
        case (.moonlight, .dark): return (0.35, 0.08)
        case (.sunrise, .light): return (0.28, 0.32)
        case (.day, .light), (.sunset, .light): return (0.93, 0.32)
        default: return (0.96, 0.9)
        }
    }

    // On wide screens, let the hills on either side absorb the extra width.
    // Keep the centre of the painting (sun, moon and reflection) at 1:1.
    @ViewBuilder private func landscape(width: CGFloat) -> some View {
        let image = Image(night ? "HomeMoonlight" : "HomeSunrise").resizable()
        if width <= artHeight {
            image.frame(width: width, height: artHeight)
        } else {
            let middle = 0.2 * artHeight
            let extra = (width * 0.2 - middle) / 2
            let left = 0.33 * width + extra
            let right = 0.47 * width + extra
            HStack(spacing: 0) {
                image.frame(width: left / 0.33, height: artHeight)
                    .frame(width: left, alignment: .leading).clipped()
                image.frame(width: middle / 0.2, height: artHeight)
                    .offset(x: middle * 0.35)
                    .frame(width: middle, alignment: .center).clipped()
                image.frame(width: right / 0.47, height: artHeight)
                    .frame(width: right, alignment: .trailing).clipped()
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    // The painting runs under side safe areas (the status bar strip on an open
    // iPhone Duo, the notch in landscape); the boat and the logbook keep clear.
    // Inside a scroll view the proxy reports no insets, so compare the bounds
    // the header was given with the bounds the painting extends to.
    var body: some View {
        GeometryReader { bounds in
            let safe = bounds.frame(in: .global)
            painting(safe: safe)
                .ignoresSafeArea(.container, edges: .horizontal)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func painting(safe: CGRect) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let full = proxy.frame(in: .global)
            let edges = (leading: max(0, safe.minX - full.minX) + drawnOut.leading,
                         trailing: max(0, full.maxX - safe.maxX) + drawnOut.trailing)
            let inner = width - edges.leading - edges.trailing
            let moving = isVisible && !reduceMotion && phase == .active
            ZStack(alignment: .bottom) {
                sky
                ZStack(alignment: .bottom) {
                    landscape(width: width)
                        .id(night)
                        .transition(.opacity)
                        .overlay {
                            // Keep status icons and text legible in both appearances,
                            // even with a light phone after sunset or dark at noon.
                            LinearGradient(stops: [
                                .init(color: sky, location: 0),
                                .init(color: sky.opacity(mist.high), location: 0.40),
                                .init(color: sky.opacity(mist.low), location: 0.60),
                                .init(color: .clear, location: 0.74),
                                .init(color: .clear, location: 0.88),
                                .init(color: light.sea, location: 1)
                            ], startPoint: .top, endPoint: .bottom)
                        }
                    TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !moving)) { tick in
                        let t = moving ? tick.date.timeIntervalSinceReferenceDate : 0
                        let swell = t * 2 * .pi / 5.6
                        ZStack(alignment: .bottom) {
                            switch subject {
                            case .boat(let boatSize):
                                Image("MonthBoat")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: boatSize, height: boatSize)
                                    .shadow(color: .black.opacity(0.13), radius: 3, y: 3)
                                    .rotationEffect(.degrees(1.65 * cos(swell)), anchor: .bottom)
                                    .offset(x: sin(swell * 0.5) * 2, y: sin(swell) * 3)
                                    .padding(.bottom, artHeight * 0.193)
                                    // The boat floats, so it keeps clear of a side status bar;
                                    // the cliffs run to the edge as painted.
                                    .padding(.trailing, max(10, (inner - 1000) / 2 + 24) + edges.trailing)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            case .logbook(let dockWidth, let motion):
                                Logbook(width: dockWidth, night: night, time: t, motion: motion)
                                    .padding(.bottom, artHeight * 0.155)
                                    // The quill stands tall enough to reach a side
                                    // status bar, so the pier ends short of it.
                                    .padding(.trailing, edges.trailing)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            case .telescope(let cliffWidth):
                                StatsTelescope(width: cliffWidth, night: night, time: t)
                                    .padding(.bottom, artHeight * 0.191)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            case .lighthouse(let cliffWidth):
                                BudgetLighthouse(width: cliffWidth, night: night, time: t)
                                    .padding(.bottom, artHeight * 0.191)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }

                            // Independent crests pass in front of the scene. Each
                            // has a different wavelength, velocity and phase.
                            Wave(phase: swell * 0.68, cycles: 1.25)
                                .fill(LinearGradient(colors: [HomeColors.mint.opacity(0.4), light.sea],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(height: artHeight * 0.225)
                            Wave(phase: -swell * 0.54, cycles: 1.03)
                                .fill(light.sea.opacity(0.83))
                                .frame(height: artHeight * 0.195)
                        }
                    }
                }
                .frame(height: artHeight)
                // The progress bar starts just below the last wave.
                .offset(y: artHeight * 0.105)
            }
            .frame(width: width, height: proxy.size.height, alignment: .bottom)
        }
        .clipped()
    }
}

private struct Wave: Shape {
    let phase: Double
    let cycles: Double

    func path(in rect: CGRect) -> Path {
        let amplitude = rect.height * 0.095
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.height))
        for index in 0...80 {
            let u = Double(index) / 80
            let angle = u * 2 * .pi * cycles + phase
            let y = amplitude * (1.6 + sin(angle) + 0.28 * sin(angle * 2 + phase))
            path.addLine(to: CGPoint(x: rect.width * u, y: y))
        }
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.closeSubpath()
        return path
    }
}

/// The pair of waves next to the wordmark.
struct HomeMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for y in [0.0, 0.43] {
            path.move(to: CGPoint(x: 0, y: y + 0.5))
            path.addCurve(to: CGPoint(x: 1, y: y + 0.02),
                          control1: CGPoint(x: 0.33, y: y - 0.4),
                          control2: CGPoint(x: 0.62, y: y + 0.61))
            path.addCurve(to: CGPoint(x: 0, y: y + 0.5),
                          control1: CGPoint(x: 0.74, y: y + 0.89),
                          control2: CGPoint(x: 0.34, y: y - 0.05))
            path.closeSubpath()
        }
        return path.applying(CGAffineTransform(scaleX: rect.width, y: rect.height))
    }
}
