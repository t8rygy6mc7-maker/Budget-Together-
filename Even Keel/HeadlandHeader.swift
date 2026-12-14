import SwiftUI

/// The shorter coastal header shared by Budget and Stats.
struct HeadlandHeader<Totals: View>: View {
    enum Landmark { case lighthouse, telescope }
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showPeople = false
    @Namespace private var morph
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 72
    let title: LocalizedStringResource
    let amount: Double
    let caption: LocalizedStringResource
    let landmark: Landmark
    let width: CGFloat
    let isVisible: Bool
    @ViewBuilder var totals: Totals

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let hour = Calendar.current.component(.hour, from: tick.date)
            let light = HomeLight(hour: hour)
            let margin = max(18, min(32, width * 0.055))
            let height = min(420, width * 0.83)
            let stacked = typeSize.prefersStackedLayout
            let telescope = landmark == .telescope
            let cliff = min(275, width * (stacked ? 0.43 : (telescope ? 0.49 : 0.52)))
            let inset = stacked ? cliff * (telescope ? 0.84 : 0.69) + 74 : height * (telescope ? 0.33 : 0.30)
            // Reserve the height of the glass above the shoreline even if a
            // long amount shrinks to fit, keeping the month control clear.
            let clearance = telescope && !stacked ? max(0, cliff * 5 / 6 + height * 0.086 + 10 - inset) : 0
            let subject: CoastalScene.Subject = telescope ? .telescope(width: cliff) : .lighthouse(width: cliff)
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 7) {
                    CoastalControls(title: title, showPeople: $showPeople, morph: morph)
                    headline
                        .frame(minHeight: clearance, alignment: .topLeading)
                        .padding(.trailing, stacked ? 0 : cliff * (telescope ? 0.80 : 0.75))
                }
                .foregroundStyle(HomeColors.ink)
                .padding(.horizontal, margin)
                .padding(.bottom, inset)
                .readableColumn(1040)
                .background {
                    CoastalScene(light: light, artHeight: height,
                                 subject: subject, isVisible: isVisible)
                        .padding(.top, -120)
                        .appAnimation(.easeInOut(duration: 1.4), value: light)
                }

                totals
                    .padding(.horizontal, margin)
                    .padding(.bottom, 44)
                    .readableColumn(1040)
                    .background(light.sea)
                    .padding(.bottom, -30)
            }
        }
        .sheet(isPresented: $showPeople) {
            PeopleSheet().morphs(from: "people", in: morph)
        }
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(amount > 0 && amount < 1 ? Fmt.money2(amount) : Fmt.money(amount))
                .font(.system(size: amountSize, weight: .heavy))
                .tracking(-1.5)
                .lineLimit(1).minimumScaleFactor(0.22)
                .contentTransition(.numericText())
            Text(caption)
                .font(.title3.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, typeSize.prefersStackedLayout ? 0 : -6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .appAnimation(.snappy(duration: 0.35), value: amount)
    }
}
