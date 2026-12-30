import SwiftUI
import ToiletKit

struct FaultsView: View {
    private enum Part: CaseIterable {
        case codes, symptoms, log

        var title: String {
            switch self {
            case .codes: return "faults.codes"
            case .symptoms: return "faults.symptoms"
            case .log: return "faults.log"
            }
        }
    }

    @EnvironmentObject private var store: ToiletStore
    @State private var part = Example.page == "symptoms" ? Part.symptoms : Example.page == "log" ? .log : .codes
    @State private var openCode: Int? = Example.isShown ? 0x040B : nil

    var body: some View {
        List {
            Section {
                Picker(tr("faults.show"), selection: $part) {
                    ForEach(Part.allCases, id: \.self) { Text(tr($0.title)) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            switch part {
            case .codes:
                warning
                codes
            case .symptoms:
                warning
                SymptomList(features: store.features)
            case .log: FaultLog()
            }
        }
        .navigationTitle(tr("faults.title"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await store.readErrors()
            if part == .log { await store.readDescalings() }
        }
        // Shown now, so not new the next time. The marks stay until the page is left.
        .onChange(of: store.errors.value, initial: true) { if !Example.isShown { store.keepFaultsAsSeen() } }
        .onDisappear { store.faultsAreSeen() }
        // Not .task: another tab must not break off a reading under way.
        .onChange(of: part) {
            if part == .log, case .notRead = store.descalings { Task { await store.readDescalings() } }
        }
    }

    private var warning: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text(tr("faults.warningTitle"))
                }
                .bold()
                Text(tr("faults.warning"))
            }
            .font(.footnote)
            .listRowBackground(Color.orange.opacity(0.14))
        }
    }

    @ViewBuilder
    private var codes: some View {
        if let now = store.status.value?.errorCode, now != 0 {
            Section(tr("faults.now")) {
                Label("\(Texts.errorCode(now)) \(Texts.error(now))", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.fault)
            }
        }
        switch store.errors {
        case .value:
            let list = ErrorSummary.list(store.correctedErrors)
            if list.isEmpty { Section { Text(tr("faults.none")) } }
            ForEach(modules(of: list), id: \.self) { module in
                Section(Texts.module(module)) {
                    ForEach(list.filter { $0.module == module }) { row($0) }
                }
            }
            if !list.isEmpty {
                Section {
                    ShareLink(tr("faults.shareAll"), item: Texts.share(store.correctedErrors, model: store.model))
                } footer: {
                    Text(tr("faults.hint"))
                }
            }
        case .failed(let reason):
            Section {
                Text(reason).foregroundStyle(.orange)
                Button(tr("common.tryAgain")) { Task { await store.readErrors() } }
            }
        case .absent:
            Section { Text(tr("faults.notStored")) }
        case .notRead, .loading:
            Section { HStack { Text(tr("faults.reading")); Spacer(); ProgressView() } }
        }
    }

    /// In the order of the list: the module with the most frequent fault first.
    private func modules(of list: [ErrorSummary]) -> [Int] {
        list.reduce(into: []) { if !$0.contains($1.module) { $0.append($1.module) } }
    }

    @ViewBuilder
    private func row(_ summary: ErrorSummary) -> some View {
        Button { openCode = openCode == summary.code ? nil : summary.code } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    (Text(Texts.errorCode(summary.code)).bold() + Text(" \(Texts.errorWithoutModule(summary.code))"))
                        .foregroundStyle(.primary)
                    if store.newCodes.contains(summary.code) { NewMark() }
                    Text(Texts.occurrences(summary))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "questionmark.circle").font(.title3).foregroundStyle(Theme.accent)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.fault.opacity(0.14))
        if openCode == summary.code {
            ReasonList(reasons: Texts.reasons(summary.code))
            ShareLink(tr("faults.shareOne"), item: Texts.share(summary, model: store.model))
        }
    }
}

/// On a fault that was not there the last time.
private struct NewMark: View {
    var body: some View {
        Text(tr("faults.new"))
            .font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Theme.fault, in: Capsule())
    }
}

private struct ReasonList: View {
    let reasons: [Reason]

    var body: some View {
        if reasons.isEmpty { Text(tr("faults.noHelp")) }
        ForEach(reasons, id: \.self) { reason in
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("faults.cause")).font(.footnote.bold())
                Text(reason.cause)
                Text(tr("faults.measure")).font(.footnote.bold()).padding(.top, 4)
                Text(reason.action)
            }
            .font(.subheadline)
        }
    }
}

private struct SymptomList: View {
    let features: Set<Feature>

    var body: some View {
        ForEach(Texts.symptoms.filter { $0.belongs(to: features) }) { group in
            Section(tr(group.title)) {
                ForEach(group.items) { item in
                    DisclosureGroup(tr(item.symptom)) { ReasonList(reasons: item.reasons) }
                }
            }
        }
    }
}

/// Every fault and descaling by itself, day by day, newest first.
private struct FaultLog: View {
    @EnvironmentObject private var store: ToiletStore
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth = 64

    var body: some View {
        if store.model.hasClock, store.measuredSecondsAhead == nil {
            Section {
                Stepper(
                    tr(store.minutesAhead < 0 ? "clock.behind" : "clock.ahead", Texts.minutes(abs(store.minutesAhead))),
                    value: $store.minutesAhead, in: -720...720
                )
            } footer: {
                Text(tr("clock.set"))
            }
        }
        state(of: store.errors, absent: "faults.notStored") { await store.readErrors() }
        state(of: store.descalings) { await store.readDescalings() }
        let entries = store.logEntries
        if entries.isEmpty, store.errors.value != nil, !store.descalings.isLoading {
            Section { Text(tr("faults.none")) }
        }
        ForEach(Array(LogDay.list(entries).enumerated()), id: \.offset) { _, day in
            Section(Texts.heading(day.day)) {
                ForEach(Array(day.entries.enumerated()), id: \.offset) { _, entry in line(entry) }
            }
        }
        if !entries.isEmpty {
            Section {
                ShareLink(tr("faults.shareAll"), item: Texts.share(entries, model: store.model))
                    .disabled(store.errors.isLoading || store.descalings.isLoading)
            } footer: {
                if let note = store.clockNote { Text(note) }
            }
        }
    }

    private func line(_ entry: LogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let date = entry.date {
                Text(date.formatted(date: .omitted, time: .shortened))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: timeWidth, alignment: .leading)
            }
            if let code = entry.code {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Texts.errorCode(code)).bold() + Text(" \(Texts.error(code))")
                    if entry.isNew { NewMark() }
                }
            } else {
                Text("\(Image(systemName: "checkmark")) \(Texts.logText(entry))").foregroundStyle(Theme.accent)
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    /// Only while something is read, or when it could not be.
    @ViewBuilder
    private func state<Value>(
        of reading: Reading<Value>, absent: String? = nil, again: @escaping () async -> Void
    ) -> some View {
        switch reading {
        case .value: EmptyView()
        case .absent: if let absent { Section { Text(tr(absent)) } }
        case .failed(let reason):
            Section {
                Text(reason).foregroundStyle(.orange)
                Button(tr("common.tryAgain")) { Task { await again() } }
            }
        case .notRead, .loading:
            Section { HStack { Text(tr("common.loading")); Spacer(); ProgressView() } }
        }
    }
}
