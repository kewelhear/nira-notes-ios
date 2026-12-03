import SwiftUI

@main
struct NiraNotesApp: App {
    @State private var store = LibraryStore()
    @State private var pendingOpenURL: URL?

    var body: some Scene {
        WindowGroup {
            LibraryRootView(
                store: store,
                pendingOpenURL: $pendingOpenURL
            )
            .onOpenURL { url in
                pendingOpenURL = url
            }
        }
    }
}
