import SwiftUI

/// Uses the illustrations for the shipped category identities. An edited or
/// custom category keeps the symbol and color the household picked for it.
struct CategoryTile: View {
    let bucket: Bucket

    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 32

    init(bucket: Bucket, size: CGFloat = 32) {
        self.bucket = bucket
        _size = ScaledMetric(wrappedValue: size, relativeTo: .subheadline)
    }

    private static let artwork = [
        "housing": "CategoryHousing", "food": "CategoryFood",
        "transport": "CategoryTransport", "fun": "CategoryFun",
        "shopping": "CategoryShopping", "personal": "CategoryHealth",
        "subs": "CategorySubscriptions", "savings": "CategorySavings",
    ]

    private var imageName: String? {
        guard let name = Self.artwork[bucket.id],
              let original = Bucket.builtIn(bucket.id),
              original.symbol == bucket.symbol,
              original.hex == bucket.hex, original.lightHex == bucket.lightHex else { return nil }
        return name
    }

    var body: some View {
        Group {
            if let imageName {
                Image(imageName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size - 4, height: size - 4)
                    .frame(width: size, height: size)
                    .background(bucket.tint,
                                in: RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
            } else {
                IconTile(symbol: bucket.symbol, color: bucket.color, fill: bucket.tint)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A brief confirmation that settles into a readable, static status symbol.
/// The surrounding receipt or goal row supplies the spoken confirmation.
struct MoneyStamp: View {
    enum Kind {
        case receipt, savings, completedGoal

        var symbol: String {
            switch self {
            case .receipt, .completedGoal: "checkmark"
            case .savings: "sparkle"
            }
        }
    }

    let kind: Kind
    let size: CGFloat
    var plays: Bool = false
    var celebrates: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false
    @State private var glintsVisible = false

    // Built once rather than per body: `Color(hex:)` parses with a `Scanner`,
    // and this body runs again each time the landing changes state.
    private static let brass = Color(dark: "F5C15E", light: "98670A")
    private static let goldFace = LinearGradient(colors: [Color(hex: "FFF0BD"), Color(hex: "D99731")],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let mintFace = LinearGradient(colors: [Color(hex: "E8F1C9"), Color(hex: "86C9A8")],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let rim = Color(hex: "234D37").opacity(0.35)
    private static let ink = Color(hex: "173E2C")

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Self.brass, lineWidth: 1.5)
                .scaleEffect(landed ? 1.55 : 0.77)
                .opacity(landed ? 0 : 0.6)
                .opacity(plays && !reduceMotion ? 1 : 0)

            coin
                .scaleEffect(plays && !reduceMotion && !landed ? 0.78 : 1)
                .rotationEffect(.degrees(plays && !reduceMotion && !landed ? -15 : 0))
                .offset(y: plays && !reduceMotion && !landed ? -size * 0.23 : 0)

            if celebrates, !reduceMotion {
                glint(size: 9, x: -0.63, y: -0.32)
                glint(size: 7, x: 0.63, y: -0.46)
                glint(size: 5, x: 0.74, y: 0.08)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: reduceMotion) {
            guard plays else { return }
            if reduceMotion {
                landed = true
                glintsVisible = false
            } else {
                guard !landed else { return }
                try? await Task.sleep(for: .milliseconds(55))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.34, dampingFraction: 0.66)) {
                    landed = true
                    glintsVisible = celebrates
                }
                guard celebrates else { return }
                try? await Task.sleep(for: .milliseconds(230))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.24)) { glintsVisible = false }
            }
        }
    }

    private func glint(size: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Self.brass)
            .scaleEffect(glintsVisible ? 1 : 0.5)
            .offset(x: x * self.size, y: y * self.size)
            .opacity(glintsVisible ? 1 : 0)
    }

    private var coin: some View {
        Circle()
            .fill(kind == .completedGoal ? Self.goldFace : Self.mintFace)
            .overlay {
                Circle().strokeBorder(Self.rim, lineWidth: 1)
                    .padding(size * 0.12)
            }
            .overlay {
                Image(systemName: kind.symbol)
                    .font(.system(size: size * 0.39, weight: .bold))
                    .foregroundStyle(Self.ink)
            }
    }
}
