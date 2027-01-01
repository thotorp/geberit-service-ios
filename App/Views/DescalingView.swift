import SwiftUI
import ToiletKit

struct DescalingView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isAskingStart = false
    @State private var isAskingConfirm = false
    @State private var isAskingCancel = false
    @State private var message: String?

    var body: some View {
        List {
            if store.has(.descaling) {
                Section {
                    step(1, tr("descaling.prepare"), tr("descaling.prepareText"), isNow: step == .preparing) {
                        if hasPlug { drawing("maintenancePlugOut", tr("descaling.plugOut")) }
                    }
                    step(2, tr("descaling.fill"), fillText, isNow: step?.needsUser == true) {
                        if hasPlug {
                            Picture("maintenanceDescaling")
                            drawing("maintenancePlugIn", tr("descaling.plugIn"))
                        }
                    }
                    step(3, tr("descaling.run"), runText, isNow: step == .descaling || step == .flushing) { EmptyView() }
                }
                statusBox
                buttons
                if store.descaling.value?.isShowerLocked == true, step == .idle {
                    Section {
                        Button(tr("descaling.unlock")) { Task { await unlock() } }
                            .disabled(store.isSending || store.unfinishedReason != nil)
                    } footer: {
                        Text(tr("descaling.unlockNote"))
                    }
                }
            } else {
                Section { Text(tr("descaling.notHere")) }
            }
            Section {
                WaterHardnessRow()
                ReadingRow(tr("descaling.locked"), store.descaling) { Texts.days($0.daysUntilDescaling + $0.daysOfGrace) }
                if store.model.hasClock { NavigationLink(tr("descaling.earlier")) { DescalingLogView() } }
            }
        }
        .navigationTitle(tr("descaling.title"))
        .navigationBarTitleDisplayMode(.inline)
        .keepsScreenOn()
        .task { await store.readSettings([.common(.waterHardness)]) }
        .confirmationDialog(
            tr("descaling.askStart"),
            isPresented: $isAskingStart, titleVisibility: .visible
        ) {
            Button(tr("descaling.start")) { give(.startDescaling) }
            Button(tr("common.cancel"), role: .cancel) {}
        }
        .confirmationDialog(
            tr("descaling.askContinue"),
            isPresented: $isAskingConfirm, titleVisibility: .visible
        ) {
            Button(tr("descaling.continue")) { give(.confirmDescalingStep) }
            Button(tr("common.cancel"), role: .cancel) {}
        }
        .confirmationDialog(
            tr("descaling.askStop"),
            isPresented: $isAskingCancel, titleVisibility: .visible
        ) {
            Button(tr("descaling.stop"), role: .destructive) { give(.cancelDescaling) }
            Button(tr("descaling.letRun"), role: .cancel) {}
        }
        .message($message)
    }

    private var step: DescalingStep? { store.descalingStep }

    @ViewBuilder
    private var statusBox: some View {
        switch step {
        case .idle:
            if store.isDescaled { Section { StatusBox(.good, tr("descaling.complete")) } }
        case .preparing:
            Section { StatusBox(.wait, tr("descaling.preparing")) }
        case .waitingForUser:
            Section { StatusBox(.good, tr("descaling.fillNow")) }
        case .waitingAgain:
            Section { StatusBox(.wait, tr("descaling.waitsAgain")) }
        case .descaling:
            Section {
                StatusBox(.wait, tr("descaling.running"))
            } footer: {
                Text(tr("descaling.meanwhile"))
            }
        case .flushing:
            Section { StatusBox(.wait, tr("descaling.flushes")) }
        case .unknown, .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Section {
            switch step {
            case .idle:
                MainButton(
                    title: tr("descaling.start"), isBusy: store.isSending, isLocked: store.unfinishedReason != nil
                ) { isAskingStart = true }
            case .waitingForUser:
                MainButton(title: tr("descaling.filled"), isBusy: store.isSending) { isAskingConfirm = true }
            case .waitingAgain:
                MainButton(title: tr("descaling.next"), isBusy: store.isSending) { isAskingConfirm = true }
            case .none:
                HStack { Text(tr("descaling.readingStatus")); Spacer(); ProgressView() }
            case .preparing, .descaling, .flushing, .unknown:
                EmptyView()
            }
        } footer: {
            if step == .idle, let reason = store.unfinishedReason { Text(reason) }
        }
        Section {
            if step?.needsUser == true || step == .descaling || step == .preparing {
                Button(tr("descaling.stop"), role: .destructive) { isAskingCancel = true }
                    .disabled(store.isSending)
            }
        } footer: {
            if case .unknown(let number) = step { Text(tr("descaling.unknownStep", "\(number)")) }
            else if let step, step != .idle, step != .descaling { Text(tr("descaling.goesOn")) }
        }
    }

    private var fillText: String {
        switch step {
        case .waitingForUser: return tr("descaling.fillNow")
        case .waitingAgain: return tr("descaling.waitsAgain")
        default: return tr("descaling.keepOpen")
        }
    }

    private var runText: String {
        if step == .flushing { return tr("descaling.flushes") }
        let minutes = store.status.value?.descalingMinutesLeft ?? 0
        return step == .descaling && minutes > 0 ? tr("descaling.left", Texts.minutes(minutes)) : tr("descaling.showsTime")
    }

    /// The opening for the agent is behind the lid, under a plug. On a Tuma it is elsewhere.
    private var hasPlug: Bool { store.model.isMera || store.model == .sela }

    private func drawing(_ picture: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption).font(.subheadline)
            Picture(picture)
        }
        .padding(.top, 6)
    }

    private func step<More: View>(
        _ number: Int, _ title: String, _ text: String, isNow: Bool, @ViewBuilder more: () -> More
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: isNow ? "\(number).circle.fill" : "\(number).circle")
                .font(.title2).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
                more()
            }
        }
    }

    private func unlock() async {
        switch await store.send(.unlockShower) {
        case .accepted: await store.readMaintenance()
        case .stopped(let reason): message = reason
        case .unsure: message = Texts.unsure
        }
    }

    private func give(_ command: Command) {
        Task {
            switch await store.send(command) {
            case .accepted: await store.readStatus()
            case .stopped(let reason): message = reason
            case .unsure: message = Texts.unsure
            }
        }
    }
}

private struct WaterHardnessRow: View {
    @EnvironmentObject private var store: ToiletStore
    private let setting = Setting.common(.waterHardness)

    var body: some View {
        if let value = store.setting(setting).value {
            Picker(tr("hardness.title"), selection: Binding(
                get: { value },
                set: { new in Task { await store.save(setting, new) } }
            )) {
                Text(tr("hardness.soft")).tag(0)
                Text(tr("hardness.medium")).tag(1)
                Text(tr("hardness.hard")).tag(2)
            }
            .disabled(store.savingSetting != nil)
        } else {
            ReadingRow(tr("hardness.title"), store.setting(setting)) { "\($0)" }
        }
        if let message = store.settingMessage { Text(message).font(.footnote).foregroundStyle(.orange) }
    }
}

private struct DescalingLogView: View {
    @EnvironmentObject private var store: ToiletStore

    var body: some View {
        List {
            switch store.descalings {
            case .value(let events) where events.isEmpty:
                Text(tr("descaling.none"))
            case .value(let events):
                ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                    LabeledContent(
                        event.kind == .descaling ? tr("descaling.descaled") : tr("descaling.reminder"),
                        value: Texts.day(event.date)
                    )
                }
            case .failed(let reason):
                Text(reason).foregroundStyle(.orange)
                Button(tr("common.tryAgain")) { Task { await store.readDescalings() } }
            case .absent:
                Text(tr("descaling.notStored"))
            case .notRead, .loading:
                HStack { Text(tr("common.loading")); Spacer(); ProgressView() }
            }
        }
        .navigationTitle(tr("descaling.earlier"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if case .notRead = store.descalings { await store.readDescalings() } }
    }
}
