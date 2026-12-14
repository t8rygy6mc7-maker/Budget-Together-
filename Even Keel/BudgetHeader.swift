import SwiftUI

struct BudgetHeader: View {
    @EnvironmentObject private var model: AppModel
    let width: CGFloat
    let isVisible: Bool

    var body: some View {
        HeadlandHeader(title: "Budget", amount: model.hasPlan ? model.plannedTotal : model.spent,
                       caption: caption, landmark: .lighthouse, width: width, isVisible: isVisible) {
            totals
        }
    }

    private var caption: LocalizedStringResource {
        if model.isCurrentMonth {
            return model.hasPlan ? "planned this month" : "spent this month"
        }
        return model.hasPlan ? "planned for \(model.monthTitle)" : "spent in \(model.monthTitle)"
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.hasPlan {
                HomeMeter(fraction: model.spent / model.plannedTotal, color: HomeColors.mint,
                          track: .white.opacity(0.23), height: 9)
                AdaptiveRow {
                    Text("\(Fmt.money(model.spent)) spent")
                } figures: {
                    if model.spent - model.plannedTotal >= 0.005 {
                        let extra = model.spent - model.plannedTotal
                        Text("\(extra < 1 ? Fmt.money2(extra) : Fmt.money(extra)) over")
                    } else {
                        Text("\(Fmt.money(model.left)) left")
                    }
                }
                .font(.body.weight(.medium))
                .contentTransition(.numericText())
                if model.rollover > 0 {
                    Label("Includes \(Fmt.money(model.rollover)) carried over from \(model.previousMonthName)",
                          systemImage: "arrow.turn.down.right")
                }
                if model.hasGoalPromise {
                    Label("\(Fmt.money(model.promisedToGoals)) a month is promised to goals and hasn’t been deducted.",
                          systemImage: "target")
                }
            } else {
                Text("No limits set yet").font(.body.weight(.medium))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .font(.subheadline)
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }
}

struct BudgetLighthouse: View {
    let width: CGFloat
    let night: Bool
    let time: TimeInterval

    var body: some View {
        Image("BudgetHeadland")
            .resizable().scaledToFit()
            .frame(width: width)
            .colorMultiply(night ? Color(hex: "95B8CD") : .white)
            .overlay {
                if night {
                    Canvas { context, size in
                        // The lantern window is at 64%, 16% of the transparent art.
                        // Project a rotating horizontal beam onto the picture plane.
                        let lamp = CGPoint(x: size.width / 2 + width * 0.14,
                                           y: size.height / 2 - width * 0.689 * 0.34)
                        let angle = time * 2 * .pi / 9
                        let reach = width * 0.91
                        let dx = -cos(angle) * reach
                        let dy = sin(angle) * reach * 0.095
                        let spread = abs(dx) * 0.14
                        let end = CGPoint(x: lamp.x + dx, y: lamp.y + dy)
                        let gold = Color(hex: "FFE798")
                        if abs(dx) > 1 {
                            var cone = Path()
                            cone.move(to: lamp)
                            cone.addLine(to: CGPoint(x: end.x, y: end.y - spread))
                            cone.addLine(to: CGPoint(x: end.x, y: end.y + spread))
                            cone.closeSubpath()
                            context.fill(cone, with: .linearGradient(
                                Gradient(colors: [gold.opacity(0.6), gold.opacity(0.2), .clear]),
                                startPoint: lamp, endPoint: end))
                        }
                        let halo = width * (0.096 + 0.025 * sin(angle))
                        let glow = CGRect(origin: lamp, size: .zero).insetBy(dx: -halo, dy: -halo)
                        context.fill(Path(ellipseIn: glow), with: .radialGradient(
                            Gradient(colors: [.white, gold.opacity(0.6), .clear]),
                            center: lamp, startRadius: 1, endRadius: halo))
                    }
                    .frame(width: width * 2, height: width)
                }
            }
    }
}
