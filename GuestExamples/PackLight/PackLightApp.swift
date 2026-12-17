import SwiftUI

@main
struct PackLightApp: App {
    @AppStorage("passport") private var passport = false
    @AppStorage("charger") private var charger = false
    @AppStorage("water") private var water = false

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
                    Section {
                        Text("Less to carry. More to explore.").font(.title2.weight(.semibold))
                        Text("\([passport, charger, water].filter { $0 }.count) of 3 packed")
                            .foregroundStyle(.secondary).accessibilityIdentifier("packedCount")
                    }
                    Section("Essentials") {
                        Toggle("Passport", isOn: $passport)
                        Toggle("Charger", isOn: $charger)
                        Toggle("Water bottle", isOn: $water)
                    }
                    Section {
                        Button("Unpack everything", role: .destructive) {
                            passport = false; charger = false; water = false
                        }
                    } footer: { Text("Saved separately from Pocket Tally, including inside a LiveContainer data container.") }
                }.navigationTitle("Pack Light").tint(.orange)
            }
        }
    }
}
