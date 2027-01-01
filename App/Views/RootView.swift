import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: ToiletStore

    var body: some View {
        // Out here, so that the message about a backup is also seen when the link was lost.
        content.message($store.backupMessage)
    }

    @ViewBuilder
    private var content: some View {
        if Example.isShown {
            NavigationStack { ExampleView() }
        } else if store.isConnected {
            VStack(spacing: 0) {
                NavigationStack { HomeView() }
                if store.isDemo { DemoBar() }
            }
        } else {
            NavigationStack { ConnectView() }
        }
    }
}
