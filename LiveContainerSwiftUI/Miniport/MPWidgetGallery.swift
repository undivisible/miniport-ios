import SwiftUI
import WidgetKit

@available(iOS 17.0, *)
struct MPWidgetGallery: View {
    @ObservedObject var library: MPDevLibrary
    @State private var appID = ""
    @State private var style = WidgetStyle.paper

    private var record: WidgetRecord? {
        WidgetData.load().first { $0.id == appID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("One app per widget").font(.title2.weight(.semibold))
                Text("Long-press a widget on your Home Screen, choose Edit Widget, then select an app and style. Rectangular widgets go on your Lock Screen.")
                    .foregroundStyle(.secondary)
                Picker("App", selection: $appID) {
                    Text("Choose an allowed project").tag("")
                    ForEach(WidgetData.load()) { app in Text(app.title).tag(app.id) }
                }.pickerStyle(.menu).accessibilityIdentifier("widgetAppPicker")
                Picker("Style", selection: $style) {
                    Text("Paper").tag(WidgetStyle.paper)
                    Text("Midnight").tag(WidgetStyle.midnight)
                    Text("App color").tag(WidgetStyle.appColor)
                }.pickerStyle(.segmented).accessibilityIdentifier("widgetStylePicker")
                face(.systemSmall, label: "Small", width: 160, height: 160)
                face(.systemMedium, label: "Medium", width: 336, height: 158)
                face(.systemLarge, label: "Large", width: 336, height: 330)
                face(.accessoryRectangular, label: "Lock Screen rectangular", width: 190, height: 84)
                Text("Widget sharing is off until you enable it for a project. Revocation removes the shared payload immediately; iOS decides when an already-rendered widget refreshes. Native guest apps are trusted code, not a security sandbox.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("Widget data stays protected while your phone is locked. A refresh can show a placeholder until it unlocks; iOS may retain or redact an earlier snapshot.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(20)
        }.navigationTitle("Widgets").navigationBarTitleDisplayMode(.inline)
    }

    private func face(_ family: WidgetFamily, label: String, width: CGFloat, height: CGFloat) -> some View {
        let view = MiniportWidgetFace(record: record, style: style, family: family)
        return VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.headline)
            view.padding(16).frame(width: width, height: height)
                .background(view.background).clipShape(RoundedRectangle(cornerRadius: 20))
                .accessibilityIdentifier("family-\(label)")
        }
    }
}
