import SwiftUI

struct LogHeader<Search: View, Filters: View>: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var countSize: CGFloat = 74
    @State private var showPeople = false
    @Namespace private var morph
    let width: CGFloat
    let topInset: CGFloat
    let compact: Bool
    let isVisible: Bool
    let motion: LogbookMotion
    /// Side safe areas (the status bar strip on an open iPhone Duo). A list row
    /// can't extend into them on its own, so the painting is drawn out by hand.
    var sides = EdgeInsets()
    @ViewBuilder var search: Search
    @ViewBuilder var filters: Filters

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let hour = Calendar.current.component(.hour, from: tick.date)
            let light = HomeLight(hour: hour)
            VStack(spacing: 0) {
                if compact {
                    controls
                        .foregroundStyle(HomeColors.ink)
                        .padding(.horizontal, 20)
                        .padding(.top, topInset)
                        .padding(.bottom, 6)
                        .readableColumn(1040)
                        .background(HomeColors.paper)
                } else {
                    scene(light)
                }
                search
                    .padding(.horizontal, 20)
                    .padding(.top, compact ? 12 : 4)
                    .padding(.bottom, 13)
                    .readableColumn(840)
                filters
                    .padding(.horizontal, 20)
                    .padding(.top, 19)
                    .padding(.bottom, 10)
                    .readableColumn(840)
                    .background(HomeColors.paper, in: UnevenRoundedRectangle(
                        topLeadingRadius: 30, topTrailingRadius: 30
                    ))
            }
            .background { light.sea.padding(.leading, -sides.leading).padding(.trailing, -sides.trailing) }
        }
        .sheet(isPresented: $showPeople) {
            PeopleSheet().morphs(from: "people", in: morph)
        }
    }

    private var controls: some View {
        CoastalControls(title: "Log", showPeople: $showPeople, morph: morph)
    }

    private func scene(_ light: HomeLight) -> some View {
        let stacked = typeSize >= .xxLarge || width < 365
        let height = min(420, width * 0.83)
        let dock = min(269, width * (stacked ? 0.44 : 0.49))
        let inset = stacked ? dock + 25 : height * 0.31
        let count = model.month.entries.count
        return VStack(alignment: .leading, spacing: 6) {
            controls
            VStack(alignment: .leading, spacing: 0) {
                Text(count, format: .number)
                    .font(.system(size: countSize, weight: .heavy))
                    .tracking(-1.5)
                    .lineLimit(1).minimumScaleFactor(0.25)
                    .contentTransition(.numericText())
                    .appAnimation(.snappy(duration: 0.35), value: count)
                Text(caption(count))
                    .font(.title3.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, stacked ? 0 : -7)
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, minHeight: max(0, dock + 10 - inset), alignment: .topLeading)
            .padding(.trailing, stacked ? 0 : dock - 14)
        }
        .foregroundStyle(HomeColors.ink)
        .padding(.horizontal, max(18, min(32, width * 0.055)))
        .padding(.bottom, inset)
        .padding(.top, topInset)
        .readableColumn(1040)
        .background {
            CoastalScene(light: light, artHeight: height, subject: .logbook(width: dock, motion: motion),
                         isVisible: isVisible && !showPeople, drawnOut: sides)
                .padding(.leading, -sides.leading)
                .padding(.trailing, -sides.trailing)
                .appAnimation(.easeInOut(duration: 1.4), value: light)
        }
    }

    private func caption(_ count: Int) -> LocalizedStringResource {
        if model.isCurrentMonth {
            return count == 1 ? "entry this month" : "entries this month"
        }
        let month = model.selectedMonth.formatted(.dateTime.month(.abbreviated).year())
        return count == 1 ? "entry in \(month)" : "entries in \(month)"
    }
}
