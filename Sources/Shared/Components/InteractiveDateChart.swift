import Charts
import SwiftUI
import UIKit

/// Keep selection in data coordinates so resizing the plot never shifts the marker.
struct InteractiveDateChart<Point, Plot: View>: View {
    let points: [Point]
    let date: (Point) -> Date
    let detail: (Point) -> String
    @ViewBuilder let plot: (Date?) -> Plot
    @State private var selectedDate: Date?

    var body: some View {
        let selection = selectedDate.flatMap { value in points.first { date($0) == value } }
        VStack(alignment: .leading, spacing: 6) {
            if let point = selection ?? points.last {
                Text(detail(point))
                    .font(.caption)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            plot(selection.map(date))
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        let frame = geometry[proxy.plotAreaFrame]
                        Color.clear
                            .contentShape(Rectangle())
                            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                                select(at: tap.location, frame: frame, proxy: proxy)
                            })
                            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { drag in
                                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                                select(at: drag.location, frame: frame, proxy: proxy)
                            })
                    }
                }
        }
    }

    private func select(at location: CGPoint, frame: CGRect, proxy: ChartProxy) {
        guard frame.contains(location),
              let target: Date = proxy.value(atX: location.x - frame.minX),
              let nearest = points.min(by: {
                  abs(date($0).timeIntervalSince(target)) < abs(date($1).timeIntervalSince(target))
              }) else { return }
        let timestamp = date(nearest)
        guard timestamp != selectedDate else { return }
        selectedDate = timestamp
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

struct ChartSelectionRule: ChartContent {
    let date: Date?

    var body: some ChartContent {
        if let date = date {
            RuleMark(x: .value("Auswahl", date))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(Color.secondary)
        }
    }
}
