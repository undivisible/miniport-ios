import AppIntents
import SwiftUI
import WidgetKit

@available(iOS 17.0, *)
public enum WidgetStyle: String, AppEnum, Sendable {
    case paper
    case midnight
    case appColor

    public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Widget style" }
    public static var caseDisplayRepresentations: [WidgetStyle: DisplayRepresentation] {
        [.paper: "Paper", .midnight: "Midnight", .appColor: "App color"]
    }
}

/// Shared by the extension and the host's widget preview.
@available(iOS 17.0, *)
public struct MiniportWidgetFace: View {
    public let record: WidgetRecord?
    public let style: WidgetStyle
    public let family: WidgetFamily

    public init(record: WidgetRecord?, style: WidgetStyle, family: WidgetFamily) {
        self.record = record
        self.style = style
        self.family = family
    }

    private var isAccessory: Bool { family == .accessoryRectangular }
    private var ink: Color {
        isAccessory ? .primary : (style == .paper ? Color(red: 0.15, green: 0.14, blue: 0.12) : .white)
    }

    public var background: Color {
        if isAccessory { return Color(uiColor: .secondarySystemBackground) }
        switch style {
        case .paper: return Color(red: 0.97, green: 0.95, blue: 0.90)
        case .midnight: return Color(red: 0.09, green: 0.10, blue: 0.12)
        case .appColor:
            // Stable identity color; the payload deliberately contains no executable styling.
            let seed = (record?.id ?? "miniport").utf8.reduce(0) { ($0 + Int($1)) % 360 }
            return Color(hue: Double(seed) / 360, saturation: 0.55, brightness: 0.36)
        }
    }

    public var body: some View {
        Group {
            if let record {
                content(record)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: [record.title, record.subtitle, record.value, record.unit]
                        .filter { !$0.isEmpty }.joined(separator: ", ")))
            } else {
                emptyState
            }
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { background }
    }

    @ViewBuilder
    private func content(_ record: WidgetRecord) -> some View {
        if isAccessory {
            VStack(alignment: .leading, spacing: 2) {
                Label { Text(verbatim: record.title) } icon: { symbol(record) }
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text(verbatim: record.value + (record.unit.isEmpty ? "" : " " + record.unit))
                    .font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(verbatim: record.subtitle).font(.caption2).lineLimit(1)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label { Text(verbatim: record.title) } icon: { symbol(record) }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        value(record)
                        Text(verbatim: record.unit).font(.subheadline).lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        value(record)
                        Text(verbatim: record.unit).font(.caption).lineLimit(1)
                    }
                }
                Text(verbatim: record.subtitle)
                    .font(family == .systemLarge ? .body : .caption)
                    .opacity(0.8)
                    .lineLimit(family == .systemLarge ? 4 : 2)
            }
        }
    }

    private func value(_ record: WidgetRecord) -> some View {
        Text(verbatim: record.value)
            .font(.system(family == .systemLarge ? .largeTitle : .title, design: .rounded, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    private func symbol(_ record: WidgetRecord) -> some View {
        Image(systemName: record.symbol.isEmpty ? "square.grid.2x2" : record.symbol)
            .accessibilityHidden(true)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: isAccessory ? 2 : 8) {
            Image(systemName: "square.grid.2x2").accessibilityHidden(true)
            Text("No app available").font(isAccessory ? .caption.weight(.semibold) : .headline)
            Text("Choose a widget-enabled app in Miniport, then edit this widget.")
                .font(isAccessory ? .caption2 : .caption)
                .lineLimit(isAccessory ? 2 : 4)
        }
        .accessibilityElement(children: .combine)
    }
}
