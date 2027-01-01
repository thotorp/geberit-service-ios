import SwiftUI
import ToiletKit

struct ConnectView: View {
    @EnvironmentObject private var store: ToiletStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(ToiletStore.connectsByItselfKey) private var connectsByItself = false
    @State private var message: String?

    var body: some View {
        List {
            if let warning {
                Section { Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            Section {
                ForEach(store.found) { toilet in
                    Button { choose(toilet) } label: { ToiletRow(toilet: toilet) }
                        .disabled(store.linkState == .connecting)
                        .listRowInsets(EdgeInsets())
                }
                if store.linkState == .connecting {
                    HStack { Text(tr("connect.connecting")); Spacer(); ProgressView() }
                } else if store.linkState == .searching, store.found.isEmpty {
                    HStack { Text(tr("connect.searching")); Spacer(); ProgressView() }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("signal.hint"))
                    Text(tr("connect.oneThing"))
                    Text(tr("connect.remote"))
                }
                .padding(.top, 6)
            }
            Section { Toggle(tr("connect.auto"), isOn: $connectsByItself) }
            Section {
                Button { store.startDemo() } label: { Label(tr("tour.title"), systemImage: "play.circle") }
                    .disabled(store.linkState == .connecting)
            } footer: {
                Text(tr("tour.note"))
            }
            if !store.log.isEmpty {
                Section { ShareLink(tr("log.share"), item: store.log.joined(separator: "\n")) }
            }
        }
        .navigationTitle(tr("connect.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) { if scenePhase == .active { store.search() } }
        .message($message)
    }

    private func choose(_ toilet: FoundToilet) {
        if let model = toilet.model, !model.canConnect {
            message = tr("connect.alba", Texts.model(model))
        } else {
            store.connect(toilet)
        }
    }

    private var warning: String? {
        switch store.linkState {
        case .bluetoothOff: return tr("connect.bluetoothOff")
        case .bluetoothDenied: return tr("connect.bluetoothDenied")
        default: return store.connectMessage
        }
    }
}

private struct ToiletRow: View {
    let toilet: FoundToilet

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "drop").font(.title2).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(toilet.model.map(Texts.model) ?? toilet.name).foregroundStyle(Color.primary)
                Text(note).font(.footnote).foregroundStyle(Color.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(alignment: .trailing) {
            GeometryReader { space in
                Theme.accent.opacity(0.18)
                    .frame(width: space.size.width * nearness)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    // Only the field glides: the text must not fade into the next one.
                    .animation(.easeOut(duration: 0.4), value: nearness)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// 0 at the edge of the range, 1 right beside the toilet.
    private var nearness: Double { min(1, max(0.04, (toilet.signal + 95) / 50)) }

    private var note: String {
        if toilet.model?.canConnect == false { return tr("connect.unsupported") }
        let contact = toilet.signal > -70 ? tr("signal.good") : toilet.signal > -84 ? tr("signal.medium") : tr("signal.weak")
        let line = "\(contact), \(Texts.signal(toilet.signal))"
        return toilet.model?.isTested == false ? "\(line), \(tr("connect.untested"))" : line
    }
}
