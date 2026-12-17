import Foundation

/// The complete, data-only payload available to widgets with current permission.
public struct WidgetRecord: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let symbol: String
    public let value: String
    public let unit: String

    public init(id: String, title: String, subtitle: String, symbol: String, value: String, unit: String) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.value = value
        self.unit = unit
    }
}

/// A fail-closed app-group snapshot. The host writes only currently allowed records.
public enum WidgetData {
    public static let groupID = "group.com.undivisible.miniport"
    public static let fileName = "widgets.json"

    private static var fileURL: URL? {
        #if os(iOS)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent(fileName)
        #else
        nil
        #endif
    }

    public static func load() -> [WidgetRecord] {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([WidgetRecord].self, from: data) else {
            return []
        }
        return records
    }

    public static func save(_ records: [WidgetRecord]) throws {
        guard let url = fileURL else {
            throw CocoaError(.fileNoSuchFile)
        }
        let data = try JSONEncoder().encode(records)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}
