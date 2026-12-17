import SwiftUI

@main
struct PocketTallyApp: App {
    @AppStorage("count") private var count = 0

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
                    Section {
                        Text("Make the little things count.").font(.title2.weight(.semibold))
                        Text(String(count)).font(.largeTitle.bold()).monospacedDigit()
                            .accessibilityIdentifier("count")
                        HStack {
                            Button("Decrease", systemImage: "minus") { count -= 1 }
                            Spacer()
                            Button("Increase", systemImage: "plus") { count += 1 }
                        }.buttonStyle(.bordered)
                    } footer: { Text("Saved in this app's own data container.") }
                    Section { Button("Reset count", role: .destructive) { count = 0 } }
                }.navigationTitle("Pocket Tally").tint(.teal)
            }
        }
    }
}
