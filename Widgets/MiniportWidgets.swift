import AppIntents
import SwiftUI
import WidgetKit

struct MiniportAppEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Mini-app" }
    static var defaultQuery: MiniportAppQuery { MiniportAppQuery() }

    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct MiniportAppQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [MiniportAppEntity] {
        let allowed = WidgetData.load()
        return identifiers.compactMap { id in
            allowed.first(where: { $0.id == id }).map { MiniportAppEntity(id: $0.id, title: $0.title) }
        }
    }

    func suggestedEntities() async throws -> [MiniportAppEntity] {
        WidgetData.load().map { MiniportAppEntity(id: $0.id, title: $0.title) }
    }
}

struct MiniportWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Miniport widget" }
    static var description: IntentDescription { "Choose an app with widget permission and a visual style." }

    @Parameter(title: "Mini-app") var app: MiniportAppEntity?
    @Parameter(title: "Style", default: .paper) var style: WidgetStyle
}

// Entries retain identifiers, never a copy of potentially revoked app data.
struct MiniportEntry: TimelineEntry {
    let date: Date
    let appID: String?
    let style: WidgetStyle
}

struct MiniportProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MiniportEntry {
        MiniportEntry(date: .now, appID: nil, style: .paper)
    }

    func snapshot(for configuration: MiniportWidgetIntent, in context: Context) async -> MiniportEntry {
        entry(for: configuration)
    }

    func timeline(for configuration: MiniportWidgetIntent, in context: Context) async -> Timeline<MiniportEntry> {
        let current = entry(for: configuration)
        return Timeline(entries: [current], policy: .after(current.date.addingTimeInterval(30 * 60)))
    }

    private func entry(for configuration: MiniportWidgetIntent) -> MiniportEntry {
        MiniportEntry(date: .now, appID: configuration.app?.id, style: configuration.style)
    }
}

struct MiniportWidgetEntryView: View {
    let entry: MiniportEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        // Re-read on every render, including renders of an old timeline entry.
        let record = WidgetData.load().first { $0.id == entry.appID }
        MiniportWidgetFace(record: record, style: entry.style, family: family)
            .widgetURL(record.flatMap { record in
                var url = URLComponents()
                url.scheme = "miniport"
                url.host = "app"
                url.queryItems = [URLQueryItem(name: "id", value: record.id)]
                return url.url
            })
            .privacySensitive()
    }
}

struct MiniportWidget: Widget {
    let kind = "MiniportWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: MiniportWidgetIntent.self, provider: MiniportProvider()) { entry in
            MiniportWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Miniport")
        .description("A current value from a mini-app you allow.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

@main
struct MiniportWidgets: WidgetBundle {
    var body: some Widget { MiniportWidget() }
}
