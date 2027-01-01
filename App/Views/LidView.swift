import SwiftUI
import ToiletKit

/// How far the lid opens, one step at a time.
struct LidView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var message: String?

    var body: some View {
        List {
            Section { Picture("maintenanceLid") }
            AdjustmentSections(part: .lid, message: $message)
        }
        .navigationTitle(tr("positions.lid"))
        .navigationBarTitleDisplayMode(.inline)
        // Leaving the page saves, and that waits for the lid as well. Not for ever: one that never
        // comes to rest must not keep anybody here.
        .locksBack(
            store.isSending || (store.isLidLifting && !store.hasLidHadItsTime && store.unfinished.openPart == .lid),
            tr(store.isSending ? "wait.beforeBack" : "lid.stillFirst")
        )
        .savesAdjustment()
        .message($message)
    }
}

/// The toilet's own calibration of the lid. It does not tell when it is finished, so the owner does.
struct CalibrationView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isAsking = false
    @State private var isConfirmed = false
    @State private var message: String?

    var body: some View {
        List {
            Section { Picture("maintenanceCalibrate") }
            Section {
                Text(tr("lid.whenHow"))
                reason(tr("lid.whenOpen", tr("positions.lid")))
                reason(tr("lid.whenStops"))
                reason(tr("lid.whenReplaced"))
                Text(tr("lid.whenNot"))
            } header: {
                Text(tr("lid.when"))
            }
            Section {
                Text(tr("lid.calibrateBefore"))
                Text(tr("lid.calibrateNormal"))
            }
            if store.isCalibratingLid {
                Section { StatusBox(.wait, tr("lid.calibrating")) }
                Section {
                    MainButton(title: tr("lid.stopped")) {
                        isConfirmed = true
                        Task { await store.lidHasStopped() }
                    }
                }
            } else if isConfirmed {
                Section { StatusBox(.good, tr("lid.calibrated") + " " + tr("lid.checkAfter", tr("positions.lid"))) }
            }
            Section {
                MainButton(
                    title: tr("lid.calibrate"), isBusy: store.isSending, isLocked: store.unfinishedReason != nil
                ) { isAsking = true }
            } footer: {
                if let reason = store.unfinishedReason { Text(reason) }
            }
            Section {
                ReadingRow(tr("lid.stored"), store.positions) { "\($0.lid)" }
                CalibrationRows()
            } header: {
                Text(tr("positions.lid"))
            }
        }
        .navigationTitle(tr("lid.calibration"))
        .navigationBarTitleDisplayMode(.inline)
        .locksBack(store.isCalibratingLid, tr("lid.stopFirst"))
        .keepsScreenOn()
        .confirmationDialog(tr("lid.askCalibrate"), isPresented: $isAsking, titleVisibility: .visible) {
            Button(tr("lid.calibrate")) { Task { await calibrate() } }
            Button(tr("common.cancel"), role: .cancel) {}
        }
        .message($message)
    }

    private func reason(_ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(Theme.accent)
        }
    }

    private func calibrate() async {
        isConfirmed = false
        switch await store.send(.calibrateLid) {
        case .accepted: break
        case .stopped(let reason): message = reason
        case .unsure: message = Texts.unsure
        }
    }
}

/// The position before and after the last calibration, and when it was.
struct CalibrationRows: View {
    @EnvironmentObject private var store: ToiletStore

    var body: some View {
        if let last = store.lidCalibration {
            LabeledContent(tr("lid.before"), value: text(last.before))
            LabeledContent(tr("lid.after"), value: text(last.after))
            LabeledContent(tr("lid.last"), value: Texts.day(last.date))
        }
    }

    private func text(_ position: Int?) -> String { position.map(String.init) ?? tr("common.unknown") }
}
