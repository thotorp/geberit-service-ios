import SwiftUI
import ToiletKit

struct MaintenanceView: View {
    @EnvironmentObject private var store: ToiletStore

    var body: some View {
        List {
            Section {
                NavigationLink { DescalingView() } label: {
                    ReadingRow(tr("descaling.title"), store.descaling) { Texts.days($0.daysUntilDescaling) }
                }
                if store.has(.filter) {
                    NavigationLink { FilterView() } label: {
                        ReadingRow(tr("filter.title"), store.filter) { Texts.filterDays($0) }
                    }
                }
                if store.has(.armCleaning) {
                    NavigationLink(armTitle) { ArmView() }
                }
                if store.has(.lid) { NavigationLink(tr("lid.title")) { LidView() } }
                if store.has(.armPositions) { NavigationLink(tr("armpos.title")) { ArmPositionView() } }
            } footer: {
                Text(tr("maintenance.note"))
            }
            if store.positions.value != nil {
                Section {
                    ReadingRow(tr("positions.lid"), store.has(.lid) ? store.positions : .absent) { "\($0.lid)" }
                    ReadingRow(tr("part.showerArm"), store.positions) { "\($0.showerArm)" }
                    ReadingRow(tr("part.dryerArm"), store.positions) { "\($0.dryerArm)" }
                } header: {
                    Text(tr("positions.title"))
                } footer: {
                    Text(tr("positions.note"))
                }
            }
            if store.has(.demoMode) { DemoSection() }
            if store.has(.statistics) {
                Section { NavigationLink(tr("statistics.title")) { StatisticsView() } }
            }
            if store.canBackUp {
                Section { NavigationLink(tr("backup.title")) { BackupView() } }
            }
            if store.identification.value != nil {
                Section { NavigationLink(tr("report.title")) { ReportView() } }
            }
            if store.has(.registration) { RegistrationSection() }
        }
        .navigationTitle(tr("maintenance.title"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.readMaintenance() }
        .message($store.settingMessage)
    }

    private var armTitle: String {
        store.has(.twoArms) ? tr("arms.link") : tr("arm.link")
    }
}

private struct DemoSection: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isAsking = false
    private let setting = Setting.common(.demoMode)

    var body: some View {
        Section {
            switch store.setting(setting) {
            case .value(let value):
                Toggle(tr("demo.title"), isOn: Binding(
                    get: { value != 0 },
                    set: { isOn in
                        if isOn { isAsking = true } else { Task { await store.save(setting, 0) } }
                    }
                ))
                .disabled(store.savingSetting != nil)
            case .absent:
                EmptyView()
            default:
                ReadingRow(tr("demo.title"), store.setting(setting)) { "\($0)" }
            }
        } footer: {
            Text(tr("demo.note"))
        }
        .task { await store.readSettings([setting]) }
        .confirmationDialog(tr("demo.ask"), isPresented: $isAsking, titleVisibility: .visible) {
            Button(tr("common.turnOn")) { Task { await store.save(setting, 1) } }
            Button(tr("common.cancel"), role: .cancel) {}
        }
    }
}

private struct RegistrationSection: View {
    @EnvironmentObject private var store: ToiletStore

    var body: some View {
        if case .absent = store.registration {
            EmptyView()
        } else {
            Section {
                if let value = store.registration.value {
                    Picker(tr("registration.title"), selection: Binding(
                        get: { value },
                        set: { new in Task { await store.save(new) } }
                    )) {
                        Text(tr("registration.none")).tag(Registration.none)
                        Text(tr("registration.private")).tag(Registration.privateUse)
                        Text(tr("registration.public")).tag(Registration.publicUse)
                    }
                    .disabled(store.isSavingRegistration)
                } else {
                    ReadingRow(tr("registration.title"), store.registration) { "\($0)" }
                }
            } footer: {
                Text(tr("registration.note"))
            }
            .task { if store.registration.value == nil { await store.readRegistration() } }
        }
    }
}

struct FilterView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isAsking = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                ReadingRow(tr("filter.days"), store.filter) { Texts.filterDays($0) }
                if let filter = store.filter.value {
                    LabeledContent(tr("filter.last"), value: Texts.day(filter.lastChange))
                    LabeledContent(tr("filter.count"), value: filter.numberOfChanges?.formatted() ?? tr("common.unknown"))
                }
            }
            Section {
                MainButton(title: tr("filter.done"), isBusy: store.isSending) { isAsking = true }
            } footer: {
                Text(tr("filter.note"))
            }
        }
        .navigationTitle(tr("filter.title"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(tr("filter.ask"), isPresented: $isAsking, titleVisibility: .visible) {
            Button(tr("filter.yes")) { Task { await reset() } }
            Button(tr("common.cancel"), role: .cancel) {}
        }
        .message($message)
    }

    private func reset() async {
        switch await store.send(.filterReplaced) {
        case .accepted: await store.readMaintenance()
        case .stopped(let reason): message = reason
        case .unsure: message = Texts.unsure
        }
    }
}

struct StatisticsView: View {
    @EnvironmentObject private var store: ToiletStore

    var body: some View {
        List {
            switch store.counters {
            case .value(let values):
                Section { lines(CounterLine.use, values) }
                durations(tr("statistics.last"), \.last)
                durations(tr("statistics.average"), \.average)
                section(tr("statistics.startedFrom", tr("part.analShower")), CounterLine.analStarts, values)
                section(tr("statistics.startedFrom", tr("part.ladyShower")), CounterLine.ladyStarts, values)
                section(tr("statistics.profiles"), CounterLine.profiles, values)
                Section {
                    if let count = store.descaling.value?.numberOfDescalings {
                        LabeledContent(tr("home.descalings"), value: count.formatted())
                    }
                    lines([CounterLine.armCleanings], values)
                    if store.has(.filter), let count = store.filter.value?.numberOfChanges {
                        LabeledContent(tr("filter.count"), value: count.formatted())
                    }
                }
                Section { lines(CounterLine.time, values) }
            case .failed(let reason):
                Text(reason).foregroundStyle(.orange)
                Button(tr("common.tryAgain")) { Task { await store.readCounters() } }
            case .absent:
                Text(tr("statistics.none"))
            case .notRead, .loading:
                HStack { Text(tr("statistics.reading")); Spacer(); ProgressView() }
            }
        }
        .navigationTitle(tr("statistics.title"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.readCounters() }
        .task { if case .notRead = store.counters { await store.readCounters() } }
    }

    private func shown(_ all: [CounterLine], _ values: [Int: Int]) -> [CounterLine] {
        CounterLine.shown(all, values) { store.has($0) }
    }

    @ViewBuilder
    private func section(_ title: String, _ all: [CounterLine], _ values: [Int: Int]) -> some View {
        if !shown(all, values).isEmpty { Section(title) { lines(all, values) } }
    }

    @ViewBuilder
    private func durations(_ title: String, _ value: (UseDurations) -> Int?) -> some View {
        let titles: [UseDurations.Use: String] = [
            .visit: tr("statistics.visits"), .analShower: tr("part.analShower"), .ladyShower: tr("part.ladyShower")
        ]
        let uses: [UseDurations.Use] = [.visit, .analShower, .ladyShower]
        let texts = store.durations.compactMapValues { value($0).map(Texts.duration) }
        if !texts.isEmpty {
            Section(title) {
                ForEach(uses.filter { texts[$0] != nil }, id: \.self) { use in
                    LabeledContent(titles[use] ?? "", value: texts[use] ?? "")
                }
            }
        }
    }

    private func lines(_ all: [CounterLine], _ values: [Int: Int]) -> some View {
        ForEach(shown(all, values)) { line in
            LabeledContent(line.title, value: line.text(values[line.id] ?? 0))
        }
    }
}
