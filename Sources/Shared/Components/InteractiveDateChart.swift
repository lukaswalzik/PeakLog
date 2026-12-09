import Charts
import SwiftUI
import UIKit

/// Keep selection in data coordinates so resizing the plot never shifts the marker.
struct InteractiveDateChart<Point, Plot: View>: View {
    /// Points must be ordered by ascending timestamp.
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
              !points.isEmpty else { return }

        // Heart-rate series can contain thousands of raw samples.
        var lower = 0
        var upper = points.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if date(points[middle]) < target {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        let left = date(points[max(0, lower - 1)])
        let right = date(points[min(points.count - 1, lower)])
        let timestamp = abs(left.timeIntervalSince(target)) <= abs(right.timeIntervalSince(target)) ? left : right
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
