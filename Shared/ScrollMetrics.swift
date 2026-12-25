import SwiftUI

/// Viewport-relative bounds of scrollable chat content for smart auto-scroll tracking.
struct ScrollMetrics: Equatable, Sendable {
    let minY: CGFloat
    let maxY: CGFloat
}

struct ScrollMetricsPreferenceKey: PreferenceKey {
    static let defaultValue = ScrollMetrics(minY: 0, maxY: 0)

    static func reduce(value: inout ScrollMetrics, nextValue: () -> ScrollMetrics) {
        value = nextValue()
    }
}
