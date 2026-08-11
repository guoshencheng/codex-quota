import SwiftUI
import WidgetKit

struct CodexQuotaWidget: Widget {
    let kind = "CodexQuotaWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuotaWidgetTimelineProvider()) { entry in
            QuotaWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Codex Quota")
        .description("Shows your cached Codex quota usage.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct CodexQuotaWidgetBundle: WidgetBundle {
    var body: some Widget {
        CodexQuotaWidget()
    }
}
