import SwiftUI
import ToiletKit

struct LidView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isAskingCalibration = false
    @State private var isCalibrating = false
    @State private var message: String?

    var body: some View {
        List {
            AdjustmentSections(part: .lid, message: $message)
                .disabled(isCalibrating)
            Section {
                Button {
                    isAskingCalibration = true
                } label: {
                    HStack {
                        Text(tr("lid.calibrate"))
                        if isCalibrating { Spacer(); ProgressView() }
                    }
                }
                .disabled(store.unfinished.openPart != nil || isCalibrating || store.isSending)
            } footer: {
                Text(tr("lid.calibrateNote"))
            }
        }
        .navigationTitle(tr("lid.title"))
        .navigationBarTitleDisplayMode(.inline)
        .savesAdjustment()
        .confirmationDialog(
            tr("lid.askCalibrate"),
            isPresented: $isAskingCalibration, titleVisibility: .visible
        ) {
            Button(tr("lid.calibrate")) { Task { await calibrate() } }
            Button(tr("common.cancel"), role: .cancel) {}
        }
        .message($message)
    }

    private func calibrate() async {
        isCalibrating = true
        defer { isCalibrating = false }
        switch await store.send(.calibrateLid) {
        case .accepted: try? await Task.sleep(for: .seconds(7))
        case .stopped(let reason): message = reason
        case .unsure: message = Texts.unsure
        }
    }
}
