import SwiftUI

/// Under every page while the app shows the toilet that does not exist.
struct DemoBar: View {
    @EnvironmentObject private var store: ToiletStore

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(tr("tour.title")).fontWeight(.semibold)
                Spacer()
                Button(tr("tour.end")) { store.leave() }.fontWeight(.semibold)
            }
            // The showers and the dryer need somebody on the seat.
            Toggle(tr("remote.seated"), isOn: Binding(
                get: { store.isDemoSeated }, set: { store.sitInDemo($0) }
            ))
            .font(.subheadline)
        }
        .foregroundStyle(.white)
        .tint(.green)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Theme.button, ignoresSafeAreaEdges: .bottom)
    }
}
