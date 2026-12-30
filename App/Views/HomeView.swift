import SwiftUI
import ToiletKit

private enum HomePage: Hashable {
    case remote, maintenance, faults, settings, guides
}

struct HomeView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var page: HomePage?

    var body: some View {
        List {
            if let notice {
                Section { Text(notice).font(.footnote).foregroundStyle(.secondary) }
            }
            if let unfinished {
                Section { Label(unfinished, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            if store.has(.settings) {
                Section {
                    Button { page = .remote } label: {
                        Label(tr("statistics.remote"), systemImage: "av.remote")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 76)
                            .background(Theme.button, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            Section {
                LazyVGrid(columns: [GridItem(spacing: 12), GridItem()], spacing: 12) {
                    tile(tr("maintenance.title"), "wrench.adjustable", .maintenance)
                    tile(tr("faults.title"), "checklist", .faults, hasWarning: hasFaults)
                    tile(tr("settings.title"), "slider.horizontal.3", .settings)
                    tile(tr("guides.title"), "book", .guides)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section(tr("home.data")) {
                ReadingRow(tr("home.lastDescaling"), store.descaling) { figures in
                    store.model.hasClock ? Texts.day(figures.lastDescaling) : tr("common.unknown")
                }
                ReadingRow(tr("home.nextDescaling"), store.descaling) { Texts.days($0.daysUntilDescaling) }
                ReadingRow(tr("home.descalings"), store.descaling) { $0.numberOfDescalings.formatted() }
                ReadingRow(tr("filter.last"), store.filter) { Texts.day($0.lastChange) }
                ReadingRow(tr("home.nextFilter"), store.filter) { Texts.filterDays($0) }
                ReadingRow(tr("filter.count"), store.filter) { $0.numberOfChanges?.formatted() ?? tr("common.unknown") }
                ReadingRow(CounterLine.armCleanings.title, store.armCleanings) { $0.formatted() }
            }
            Section(tr("home.info")) {
                ReadingRow(tr("home.serial"), store.identification) { $0.serialNumber }
                ReadingRow(tr("home.article"), store.identification) { $0.articleNumber }
                ReadingRow(tr("home.produced"), store.identification) { $0.productionDate }
                ReadingRow(tr("home.commissioned"), store.commissioningDate) { $0 }
                ReadingRow(tr("home.firmware"), store.firmware) { $0.main ?? tr("common.unknown") }
                if case .failed = store.identification {
                    Button(tr("common.tryAgain")) { Task { await store.readDevice(); await store.readMaintenance() } }
                }
            }
        }
        .navigationTitle(store.identification.value == nil ? tr("home.toilet") : Texts.model(store.model))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $page) { page in
            switch page {
            case .remote: RemoteView()
            case .maintenance: MaintenanceView()
            case .faults: FaultsView()
            case .settings: SettingsView()
            case .guides: GuidesView()
            }
        }
        .toolbar {
            Button { store.leave() } label: { Image(systemName: "xmark") }
                .accessibilityLabel(tr("home.disconnect"))
        }
    }

    private var hasFaults: Bool {
        store.errors.value?.isEmpty == false || (store.status.value?.errorCode ?? 0) != 0
    }

    private var notice: String? {
        guard store.identification.value != nil else { return nil }
        if store.model == .unknown || store.model == .cama {
            return tr("home.unknownModel")
        }
        return store.model.isTested ? nil
            : tr("home.untestedModel")
    }

    private var unfinished: String? {
        if let part = store.unfinished.openPart { return tr(part == .lid ? "home.lidUnfinished" : "home.armUnsaved") }
        if store.unfinished.armSteps > 0 || store.unfinished.armIsUnsure {
            return tr("home.armsUnfinished")
        }
        return nil
    }

    /// Buttons, not links: four links in one row of a list would all open at once.
    private func tile(_ title: String, _ icon: String, _ target: HomePage, hasWarning: Bool = false) -> some View {
        Button { page = target } label: {
            VStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 30, weight: .light)).foregroundStyle(Theme.accent).frame(height: 38)
                Text(title).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 116)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                if hasWarning {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.fault).padding(12)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(hasWarning ? tr("home.hasFaults") : "")
    }
}
