import SwiftUI
import ToiletKit

/// Five steps with a dryer arm, three without. The toilet does not say where the arms are, so
/// the owner looks and presses on, one step at a time.
struct ArmView: View {
    private struct Step {
        let title: String
        /// nil for what the owner does by hand.
        let command: Command?
        /// Seconds the arms need, as in Geberit's own routine.
        var seconds = 0
    }

    @EnvironmentObject private var store: ToiletStore
    @State private var isAsking = false
    /// The step under way.
    @State private var moving: Int?
    @State private var isFinished = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(spacing: 12) {
                        Text("\(index + 1)").bold().foregroundStyle(Theme.accent)
                        Text(step.title).foregroundStyle(index <= done || isFinished ? .primary : .secondary)
                        Spacer()
                        if index < done || isFinished {
                            Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                        } else if index == done, isMoving {
                            ProgressView()
                        }
                    }
                }
            } footer: {
                Text(tr("arm.note"))
            }
            if store.unfinished.armIsUnsure {
                Section {
                    Text(tr("arm.unsure", steps[done].title))
                    Button(tr("arm.yes")) { store.armStepsDone(done + 1, of: steps.count) }
                    Button(tr("arm.no")) { store.armStepsDone(done, of: steps.count) }
                }
            } else if !isFinished {
                Section {
                    MainButton(title: buttonTitle, isBusy: isMoving || store.isSending) { press() }
                }
            } else {
                Section { Label(tr("arm.finished"), systemImage: "checkmark.circle") }
            }
            if done > 0, !isMoving, !store.unfinished.armIsUnsure {
                Section {
                    Button(tr("arm.alreadyIn")) { store.armStepsDone(0, of: steps.count) }
                } footer: {
                    Text(tr("arm.alreadyInNote"))
                }
            }
        }
        .navigationTitle(store.has(.twoArms) ? tr("part.arms") : tr("part.showerArm"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isMoving)
        .keepsScreenOn()
        .confirmationDialog(
            tr("arm.ask"),
            isPresented: $isAsking, titleVisibility: .visible
        ) {
            Button(tr("arm.out")) { Task { await move() } }
            Button(tr("common.cancel"), role: .cancel) {}
        }
        .message($message)
    }

    private var isMoving: Bool { moving != nil }
    private var done: Int { moving ?? min(store.unfinished.armSteps, steps.count - 1) }

    private var steps: [Step] {
        guard store.has(.twoArms) else {
            return [
                Step(title: tr("arm.out"), command: .startArmCleaning, seconds: 3),
                Step(title: tr("arm.clean"), command: nil),
                Step(title: tr("arm.in"), command: .nextArmCleaningStep, seconds: 3)
            ]
        }
        return [
            Step(title: tr("arm.out"), command: .startArmCleaning, seconds: 3),
            Step(title: tr("arm.clean"), command: nil),
            Step(title: tr("arm.swap"), command: .nextArmCleaningStep, seconds: 6),
            Step(title: tr("arm.cleanDryer"), command: nil),
            Step(title: tr("arm.dryerIn"), command: .nextArmCleaningStep, seconds: 3)
        ]
    }

    private var buttonTitle: String { steps[done].command == nil ? tr("arm.done") : steps[done].title }

    private func press() {
        if steps[done].command == nil {
            store.armStepsDone(done + 1, of: steps.count)
        } else if done == 0 {
            isAsking = true
        } else {
            Task { await move() }
        }
    }

    private func move() async {
        let index = done
        let total = steps.count
        let step = steps[index]
        guard let command = step.command else { return }
        moving = index
        defer { moving = nil }
        switch await store.send(command) {
        case .accepted:
            // Noted at once: were the app to stop now, the same command would be the next step.
            store.armStepsDone(index + 1, of: total)
            try? await Task.sleep(for: .seconds(step.seconds))
            isFinished = index + 1 == total
            // The toilet has counted it: the first page shows the number.
            if isFinished { await store.readArmCleanings() }
        case .stopped(let reason):
            message = reason
        case .unsure:
            store.armBecameUnsure()
        }
    }
}
