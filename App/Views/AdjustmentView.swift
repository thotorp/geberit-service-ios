import SwiftUI
import ToiletKit

/// How far the shower arm and the dryer arm stick out when they are not in use. Seen on a Mera
/// Comfort: it does not change where they stop during a shower.
struct ArmPositionView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var message: String?

    var body: some View {
        List {
            AdjustmentSections(part: .showerArm, message: $message)
            AdjustmentSections(part: .dryerArm, message: $message)
        }
        .navigationTitle(tr("part.arms"))
        .navigationBarTitleDisplayMode(.inline)
        .savesAdjustment()
        .message($message)
    }
}

/// The position of one part: start, one step at a time, and save.
struct AdjustmentSections: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var isAsking = false
    let part: AdjustablePart
    @Binding var message: String?

    /// Begun and not saved, also one from an earlier connection. That one can only be saved.
    private var isOpen: Bool { store.unfinished.openPart == part }
    private var canMove: Bool { isOpen && store.canMovePart }
    private var isOtherOpen: Bool { store.unfinished.openPart != nil && !isOpen }
    private var isLid: Bool { part == .lid }

    private var title: String {
        switch part {
        case .lid: return tr("positions.lid")
        case .showerArm: return tr("part.showerArm")
        case .dryerArm: return tr("part.dryerArm")
        }
    }

    var body: some View {
        Section {
            ReadingRow(tr("lid.stored"), store.positions) { "\($0[part])" }
            if canMove {
                LabeledContent(
                    tr("lid.calculated"),
                    value: store.unfinished.adjustment?.calculated.map(String.init) ?? tr("common.unknown")
                )
                HStack(spacing: 12) {
                    moveButton(.decrease)
                    moveButton(.increase)
                }
            }
        } header: {
            Text(title)
        } footer: {
            if canMove, isLid { Text(tr("lid.waitFirst")) }
        }
        Section {
            if isOpen {
                MainButton(title: tr("lid.save"), isBusy: store.isSending) { give(.save) }
            } else {
                MainButton(title: tr("lid.start"), isBusy: store.isSending) { isAsking = true }
                    .disabled(isOtherOpen)
                    .confirmationDialog(
                        tr(isLid ? "lid.askStart" : "armpos.ask"), isPresented: $isAsking, titleVisibility: .visible
                    ) {
                        Button(tr("lid.start")) { give(.start) }
                        Button(tr("common.cancel"), role: .cancel) {}
                    }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(note)
                if canMove { Text(tr("lid.calculatedNote")) }
            }
            // All of it, also where the text is long.
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var note: String {
        if canMove { return tr(isLid ? "lid.openNote" : "armpos.openNote") }
        if isOpen { return tr(isLid ? "wait.saveLid" : "wait.saveArm") }
        return tr(isLid ? "lid.note" : "armpos.note")
    }

    private func moveButton(_ step: AdjustablePart.Step) -> some View {
        Button { give(step) } label: {
            Group {
                if isLid {
                    Label(
                        tr(step == .increase ? "lid.raise" : "lid.lower"),
                        systemImage: step == .increase ? "arrow.up" : "arrow.down"
                    )
                } else {
                    Image(systemName: step == .increase ? "plus" : "minus").frame(height: 22)
                        .accessibilityLabel(tr(step == .increase ? "setting.up" : "setting.down", title))
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(store.isSending)
    }

    private func give(_ step: AdjustablePart.Step) {
        Task {
            switch await store.send(part.command(step)) {
            case .accepted: if step == .save { await store.readSavedPositions() }
            case .stopped(let reason): message = reason
            case .unsure: message = Texts.unsure
            }
        }
    }
}

extension View {
    /// Until an adjustment is saved the toilet stays in its service state: leaving the page saves it.
    func savesAdjustment() -> some View { modifier(SavesAdjustment()) }
}

private struct SavesAdjustment: ViewModifier {
    @EnvironmentObject private var store: ToiletStore

    func body(content: Content) -> some View {
        content.keepsScreenOn().onDisappear {
            Task {
                if await store.endAdjustment() { await store.readSavedPositions() }
            }
        }
    }
}
