import SwiftUI

@main
struct GeberitServiceApp: App {
    @StateObject private var store = ToiletStore()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Look.key) private var look = Look.phone

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Theme.accent)
                .onAppear { look.apply() }
        }
        .onChange(of: scenePhase) { _, phase in
            // The remote control is dead while an app holds the connection: let go at once.
            if phase == .background { store.leaveForNow() }
            // A window that iOS has made anew does not know the look.
            if phase == .active { look.apply() }
        }
    }
}
