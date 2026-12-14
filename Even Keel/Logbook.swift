import SwiftUI

/// Times use the same reference date as the shared coastal scene's frame clock.
/// A paused clock (zero) always draws the resting pose.
enum LogbookMotion {
    case still
    case turn(start: TimeInterval, forward: Bool)
    case write(start: TimeInterval)

    func page(at time: TimeInterval) -> Double? {
        guard case let .turn(start, forward) = self else { return nil }
        let phase = (time - start) / 0.86
        guard (0...1).contains(phase) else { return nil }
        let progress = (1 - cos(.pi * phase)) / 2
        return forward ? progress : 1 - progress
    }

    func stroke(at time: TimeInterval) -> Double? {
        guard case let .write(start) = self else { return nil }
        let phase = (time - start) / 1.45
        return (0...1).contains(phase) ? phase : nil
    }
}

struct Logbook: View {
    let width: CGFloat
    let night: Bool
    let time: TimeInterval
    let motion: LogbookMotion

    // Coordinates in the 1000 x 741 dock artwork. The nib pivots on the paper.
    var body: some View {
        let page = motion.page(at: time)
        let stroke = motion.stroke(at: time)
        let breeze = sin(time * 1.65) + 0.35 * sin(time * 2.85)
        let lift = sin(.pi * (page ?? 0))
        let tip = Self.nib(at: stroke ?? 0)
        let scale = width / 1000
        ZStack(alignment: .topLeading) {
            Image("LogDock").resizable().scaledToFit().frame(width: width)
            Canvas { context, _ in
                context.scaleBy(x: scale, y: scale)
                ribbon(&context, wind: breeze)
                if let page { turn(&context, progress: page) }
                if let stroke {
                    var ink = Path()
                    for i in 0...Int(min(stroke, 0.8) * 180) {
                        let point = Self.nib(at: Double(i) / 180)
                        if i == 0 { ink.move(to: point) } else { ink.addLine(to: point) }
                    }
                    context.stroke(ink, with: .color(HomeColors.action.opacity(min(1, (1 - stroke) * 5))),
                                   style: StrokeStyle(lineWidth: 5, lineCap: .round))
                }
            }
            .frame(width: width, height: width * 0.741)
            Image("LogQuill").resizable()
                .frame(width: width * 0.34, height: width * 0.49)
                .shadow(color: .black.opacity(0.25), radius: 1, x: 1, y: 2)
                .rotationEffect(.degrees(2.4 * breeze + 3 * lift + 4 * sin((stroke ?? 0) * .pi * 12)),
                                anchor: UnitPoint(x: 0.03, y: 0.99))
                .offset(x: (tip.x - 10 + 19 * lift) * scale, y: (tip.y - 485 - 57 * lift) * scale)
        }
        .colorMultiply(night ? Color(hex: "92B7D1") : .white)
        .environment(\.layoutDirection, .leftToRight)
    }

    private static func nib(at phase: Double) -> CGPoint {
        if phase > 0.8 {
            let back = (phase - 0.8) * 5
            return CGPoint(x: 700 - 130 * back, y: 279 - 44 * sin(.pi * back))
        }
        return CGPoint(x: 570 + 162.5 * phase, y: 279 - 14 * sin(phase * .pi * 15))
    }

    private func ribbon(_ context: inout GraphicsContext, wind: Double) {
        let end = 243 + wind * 17
        var shape = Path()
        shape.move(to: CGPoint(x: 360, y: 398))
        shape.addCurve(to: CGPoint(x: end - 24, y: 602), control1: CGPoint(x: 293, y: 393),
                       control2: CGPoint(x: 313 + wind * 9, y: 513))
        shape.addLine(to: CGPoint(x: end + 21, y: 581))
        shape.addLine(to: CGPoint(x: end + 29, y: 620))
        shape.addCurve(to: CGPoint(x: 404, y: 429), control1: CGPoint(x: 345 + wind * 9, y: 527),
                       control2: CGPoint(x: 332, y: 401))
        shape.addQuadCurve(to: CGPoint(x: 360, y: 398), control: CGPoint(x: 384, y: 407))
        context.fill(shape, with: .linearGradient(Gradient(colors: [
            Color(hex: "922518"), Color(hex: "F85436"), Color(hex: "C32917"), Color(hex: "FF6048")
        ]), startPoint: CGPoint(x: 350, y: 395), endPoint: CGPoint(x: 318, y: 613)))
    }

    // Bend a ruled sheet around the sloping spine. The free edge follows
    // an arc and the middle of the paper lags as the page crosses the fold.
    private func turn(_ context: inout GraphicsContext, progress: Double) {
        let angle = progress * .pi
        let lift = sin(angle)
        func point(_ u: Double, _ v: Double) -> CGPoint {
            let a = angle - 0.36 * sin(u * .pi) * lift
            let x = 530 - 101 * v + (310 + 25 * v) * u * cos(a)
            let y = 155 + 291 * v - u * (202 * sin(a) + 24) - 51 * sin(.pi * u)
            return CGPoint(x: x, y: y)
        }
        var sheet = Path()
        sheet.move(to: point(0, 0))
        for i in 1...24 { sheet.addLine(to: point(Double(i) / 24, 0)) }
        for i in (0...24).reversed() { sheet.addLine(to: point(Double(i) / 24, 1)) }
        sheet.closeSubpath()
        context.opacity = min(1, lift * 6)
        context.fill(sheet, with: .linearGradient(Gradient(colors: [
            Color(hex: "D6A15D"), Color(hex: "FFF2C8"), Color(hex: "F3D69E")
        ]), startPoint: point(0, 0.5), endPoint: point(1, 0.5)))
        context.stroke(sheet, with: .color(.white.opacity(0.7)), lineWidth: 3)
        var rules = Path()
        for row in 1...7 {
            let v = Double(row) / 8
            rules.move(to: point(0.1, v))
            for i in 3...18 { rules.addLine(to: point(Double(i) / 20, v)) }
        }
        context.stroke(rules, with: .color(.brown.opacity(0.4)), lineWidth: 2)
    }
}
