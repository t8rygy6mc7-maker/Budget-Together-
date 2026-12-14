import SwiftUI

struct StatsHeader: View {
    @EnvironmentObject private var model: AppModel
    let width: CGFloat
    let isVisible: Bool

    var body: some View {
        HeadlandHeader(title: "Stats", amount: model.spent,
                       caption: model.isCurrentMonth ? "spent this month" : "spent in \(model.monthTitle)",
                       landmark: .telescope, width: width, isVisible: isVisible) {
            AdaptiveRow {
                Image(systemName: "arrow.down.left.circle.fill")
                    .font(.title2)
                    .foregroundStyle(HomeColors.mint)
                    .accessibilityHidden(true)
                Text("\(Self.money(model.earned)) income")
            } figures: {
                Text("\(Self.netLabel(model.net)) net")
            }
            .font(.body.weight(.medium))
            .foregroundStyle(.white)
            .contentTransition(.numericText())
            .appAnimation(.easeInOut(duration: 0.35), value: model.net)
            .accessibilityElement(children: .combine)
        }
    }

    private static func money(_ value: Double) -> String {
        if abs(value) < 0.005 { return Fmt.money(0) }
        return abs(value) < 1 ? Fmt.money2(value) : Fmt.money(value)
    }

    static func netLabel(_ net: Double) -> String {
        (net >= 0.005 ? "+" : "") + money(net)
    }
}

struct StatsTelescope: View {
    let width: CGFloat
    let night: Bool
    let time: TimeInterval

    var body: some View {
        Image("StatsTelescope")
            .resizable().scaledToFit()
            .frame(width: width)
            .colorMultiply(night ? Color(hex: "88B1CC") : .white)
            .overlay {
                // The glass occupies a tilted oval in the 1374 x 1145 illustration.
                // A short glint passes once every seven seconds.
                let phase = time.truncatingRemainder(dividingBy: 7) / 1.85
                if phase > 0 && phase < 1 {
                    let lens = width * 0.105
                    LinearGradient(colors: [.clear, .white.opacity(0.65), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: lens * 0.55, height: width * 0.28)
                        .offset(x: (phase - 0.5) * lens * 1.6)
                        .frame(width: lens, height: width * 0.204)
                        .clipShape(Ellipse())
                        .rotationEffect(.degrees(18))
                        .position(x: width * 0.238, y: width * 0.134)
                }
            }
    }
}
