import SwiftUI
import ToiletKit

/// How far the shower arm and the dryer arm stick out when they are not in use. Seen on a Mera
/// Comfort: it does not change where they stop during a shower.
struct ArmPositionView: View {
    @EnvironmentObject private var store: ToiletStore
    @State private var message: String?

    var body: some View {
        List {
            Section { Picture("maintenanceArmsIn") }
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
    @State private var isSaved = false
    let part: AdjustablePart
    @Binding var message: String?

    /// Begun and not saved, also one from an earlier connection. That one can only be saved.
    private var isOpen: Bool { store.unfinished.openPart == part }
    private var canMove: Bool { isOpen && store.canMovePart }
    private var isLid: Bool { part == .lid }
    /// The lid closes and opens again after the start. It may not be moved before it stands still.
    private var isLifting: Bool { isLid && isOpen && store.isLidLifting }
    /// What has to be finished before this one can start.
    private var lock: String? { isOpen ? nil : store.unfinishedReason }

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
            }
            if isLid { CalibrationRows() }
            HStack(spacing: 12) {
                moveButton(.decrease)
                moveButton(.increase)
            }
        } header: {
            if !isLid { Text(title) }
        } footer: {
            if isLifting {
                Text(tr("lid.stillFirst"))
            } else if !isOpen {
                Text(tr("lid.startFirst", tr("lid.start")))
            }
        }
        if isLifting {
            Section { StatusBox(.wait, tr("lid.moving")) }
            Section { MainButton(title: tr("lid.still")) { store.lidIsStill() } }
        } else if isLid, canMove {
            Section { StatusBox(.good, tr("lid.ready", tr("lid.raise"), tr("lid.lower"))) }
        } else if isSaved, store.unfinished.openPart == nil {
            Section { StatusBox(.good, tr("lid.saved")) }
        }
        Section {
            if isOpen {
                MainButton(title: tr("lid.save"), isBusy: store.isSending, isLocked: isLifting) { give(.save) }
            } else {
                MainButton(title: tr("lid.start"), isBusy: store.isSending, isLocked: lock != nil) { isAsking = true }
                    .confirmationDialog(
                        tr(isLid ? "lid.askStart" : "armpos.ask"), isPresented: $isAsking, titleVisibility: .visible
                    ) {
                        Button(tr("lid.start")) { give(.start) }
                        Button(tr("common.cancel"), role: .cancel) {}
                    }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let lock { Text(lock) }
                Text(note)
                if isLid, !isOpen { Text(tr("lid.waitFirst")) }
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
        let isLocked = !canMove || isLifting
        return Button { give(step) } label: {
            HStack(spacing: 6) {
                if isLocked { Image(systemName: "lock.fill").accessibilityHidden(true) }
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
        .disabled(store.isSending || isLocked)
    }

    private func give(_ step: AdjustablePart.Step) {
        isSaved = false
        Task {
            switch await store.send(part.command(step)) {
            case .accepted:
                isSaved = step == .save
                if isSaved { await store.readSavedPositions() }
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
