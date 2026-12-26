import SwiftUI

@main
struct NiraNotesApp: App {
    @State private var store = LibraryStore()
    @State private var agendaStore = AgendaStore()
    @State private var aiSettings = AISettingsStore()
    @State private var appSettings = AppSettingsStore()
    @State private var pendingOpenURL: URL?

    var body: some Scene {
        WindowGroup {
            LibraryRootView(
                store: store,
                agendaStore: agendaStore,
                aiSettings: aiSettings,
                appSettings: appSettings,
                pendingOpenURL: $pendingOpenURL
            )
            .preferredColorScheme(appSettings.themeMode.preferredColorScheme)
            .tint(appSettings.accentColor.swiftUIColor)
            .environment(\.locale, appSettings.appLanguage.locale)
            .onOpenURL { url in
                pendingOpenURL = url
            }
        }
    }
}
