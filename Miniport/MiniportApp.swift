import SwiftUI

@main
struct MiniportApp: App {
    @State private var library = MiniportLibrary()
    var body: some Scene {
        WindowGroup { MiniportHome(library: library).tint(.teal) }
    }
}
