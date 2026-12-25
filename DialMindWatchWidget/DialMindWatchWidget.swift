import SwiftUI
import WidgetKit

struct DialMindComplicationEntry: TimelineEntry {
    let date: Date
}

struct DialMindComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> DialMindComplicationEntry {
        DialMindComplicationEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (DialMindComplicationEntry) -> Void) {
        completion(DialMindComplicationEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DialMindComplicationEntry>) -> Void) {
        let entry = DialMindComplicationEntry(date: Date())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct DialMindComplicationView: View {
    let entry: DialMindComplicationEntry
    @Environment(\.widgetFamily) private var family

    private static let askURL = URL(string: "dialmind://ask")!

    var body: some View {
        content
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(Self.askURL)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "sparkles")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.cyan)
            }
            .widgetLabel {
                Text("腕智")
            }

        case .accessoryCorner:
            Image(systemName: "sparkles")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.cyan)
                .widgetCurvesContent()
                .widgetLabel {
                    Text("腕智")
                }

        case .accessoryRectangular:
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.cyan.opacity(0.22))
                        .frame(width: 28, height: 28)
                    Image(systemName: "mic.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.cyan)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("腕智 · 语音提问")
                        .font(.headline)
                        .lineLimit(1)
                    Text("轻点一键向 AI 提问")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

        case .accessoryInline:
            Label("腕智 · 提问", systemImage: "sparkles")

        @unknown default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "sparkles")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.cyan)
            }
        }
    }
}

struct DialMindComplicationWidget: Widget {
    let kind: String = "DialMindWatchComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DialMindComplicationProvider()) { entry in
            DialMindComplicationView(entry: entry)
        }
        .configurationDisplayName("腕智 · 语音提问")
        .description("在表盘一键打开 DialMind，快速向 AI 语音提问。")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

@main
struct DialMindWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        DialMindComplicationWidget()
    }
}
