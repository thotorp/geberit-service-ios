import SwiftUI
import ToiletKit

/// The remote control. Everything here applies to the visit in progress; nothing is stored.
struct RemoteView: View {
    @EnvironmentObject private var store: ToiletStore
    /// The function that is being started or stopped.
    @State private var pressed: RemoteFunction?
    @State private var message: String?

    var body: some View {
        List {
            Section {
                if store.status.value == nil, !store.isSeated {
                    ReadingRow(tr("home.toilet"), store.status) { _ in "" }
                } else {
                    HStack(spacing: 10) {
                        Circle().fill(store.isSeated ? Color.green : Color.secondary.opacity(0.5)).frame(width: 10, height: 10)
                        Text(tr(store.isSeated ? "remote.seated" : "remote.empty"))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Section {
                HStack(alignment: .top) {
                    functionButton(.analShower, "analShower", tr("part.analShower"))
                    if store.has(.ladyShower) { functionButton(.ladyShower, "ladyShower", tr("part.ladyShower")) }
                    if store.has(.dryer) { functionButton(.dryer, "dryer", tr("part.dryer")) }
                }
                .padding(.vertical, 6)
            } footer: {
                if !store.isSeated { Text(tr("remote.sitFirst")) }
            }
            Section {
                Button { Task { show(await store.stop()) } } label: {
                    Label(tr("remote.stop"), systemImage: "stop.circle")
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.fault)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .listRowBackground(Theme.fault.opacity(0.14))
            }
            if store.isSeated { visit }
            if store.has(.lid) {
                Section {
                    Button { Task { show(await store.send(.toggleLid)) } } label: {
                        HStack(spacing: 12) {
                            Image("lid").resizable().scaledToFit().frame(width: 26, height: 26)
                            Text(tr("remote.lid"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(store.isSeated || store.isSending)
                }
            }
        }
        .navigationTitle(tr("statistics.remote"))
        .navigationBarTitleDisplayMode(.inline)
        .keepsScreenOn()
        .onAppear { store.isRemoteShown = true }
        .onDisappear { store.isRemoteShown = false }
        .task(id: store.isSeated) {
            guard !Example.isShown else { return }
            // Somebody who has just sat down was seen in the status already.
            if !store.isSeated { await store.readStatus() }
            guard store.isSeated else { return }
            var isComplete = await store.readSession(onlyMissing: false)
            while !isComplete, !Task.isCancelled, store.isSeated {
                // Room for a late answer: it does not say which value it is.
                try? await Task.sleep(for: .seconds(3))
                isComplete = await store.readSession(onlyMissing: true)
            }
        }
        // The toilet switches the oscillation itself when a shower starts.
        .task(id: running) {
            guard running != nil, store.isSeated, !Example.isShown else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await store.readSession(.oscillation)
        }
        .message($message)
    }

    private var running: RemoteFunction? { RemoteFunction.allCases.first { store.isRunning($0) } }

    @ViewBuilder
    private var visit: some View {
        Section {
            HStack(alignment: .top) {
                valueButton(.oscillation, "oscillation", tr("remote.oscillation"))
                if store.has(.odourExtraction) { valueButton(.odourExtraction, "odourExtraction", tr("part.odour")) }
                if store.has(.seatTemperature) {
                    let item = store.seatHeatingItem
                    RoundButton(
                        icon: "seatHeating", title: tr("part.seatHeating"), size: 58, isOn: isOn(item),
                        isBusy: store.savingSession == item
                    ) {
                        Task { message = await store.setSeatHeating(!isOn(item)) }
                    }
                    .disabled(store.session[item]?.value == nil || store.savingSession != nil)
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text(tr("remote.session"))
        } footer: {
            if running == .ladyShower { Text(tr("remote.germs")) }
        }
        Section {
            ForEach(sliders) { slider in
                if let value = store.session[slider.item]?.value {
                    StepSlider(
                        title: slider.title, value: value, maximum: Setting.profile(slider.item).maximum, hasButtons: false
                    ) { message = await store.setSession(slider.item, to: $0) }
                    .disabled(store.savingSession != nil)
                } else {
                    ReadingRow(slider.title, store.session[slider.item] ?? .loading) { "\($0)" }
                }
            }
        }
    }

    private struct SliderLine: Identifiable {
        let item: ProfileSetting
        let title: String
        var id: ProfileSetting { item }
    }

    /// Those of what runs; those of the anal shower when nothing does.
    private var sliders: [SliderLine] {
        let all: [SliderLine]
        switch running {
        case .dryer:
            all = [
                SliderLine(item: .dryerTemperature, title: tr("setting.dryerTemperature")),
                SliderLine(item: .dryerFanPower, title: tr("setting.dryerFan"))
            ]
        case .ladyShower: all = shower(.ladyPressure, .ladyPosition)
        case .analShower, .none: all = shower(.analPressure, .analPosition)
        }
        return all.filter { store.sessionItems.contains($0.item) }
    }

    private func shower(_ pressure: ProfileSetting, _ position: ProfileSetting) -> [SliderLine] {
        [
            SliderLine(item: pressure, title: tr("setting.pressure")),
            SliderLine(item: position, title: tr("setting.position")),
            SliderLine(item: .waterTemperature, title: tr("part.waterTemperature"))
        ]
    }

    private func isOn(_ item: ProfileSetting) -> Bool { (store.session[item]?.value ?? 0) != 0 }

    private func functionButton(_ function: RemoteFunction, _ icon: String, _ title: String) -> some View {
        RoundButton(icon: icon, title: title, size: 76, isOn: store.isRunning(function), isBusy: pressed == function) {
            pressed = function
            Task {
                show(await store.press(function))
                pressed = nil
            }
        }
        .disabled(!store.isSeated || pressed != nil || store.isSending)
    }

    private func valueButton(_ item: ProfileSetting, _ icon: String, _ title: String) -> some View {
        RoundButton(icon: icon, title: title, size: 58, isOn: isOn(item), isBusy: store.savingSession == item) {
            Task { message = await store.setSession(item, to: isOn(item) ? 0 : 1) }
        }
        .disabled(store.session[item]?.value == nil || store.savingSession != nil)
    }

    private func show(_ result: SendResult) {
        switch result {
        case .accepted: break
        case .stopped(let reason): message = reason
        case .unsure: message = Texts.unsure
        }
    }
}

/// A round button with a name under it, filled while it is on.
private struct RoundButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let icon: String
    let title: String
    let size: CGFloat
    let isOn: Bool
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Circle().fill(isOn ? Theme.button : Theme.accent.opacity(0.12))
                    if isBusy {
                        ProgressView().tint(isOn ? .white : Theme.accent)
                    } else {
                        Image(icon).resizable().scaledToFit()
                            .frame(width: size * 0.5, height: size * 0.5)
                            .foregroundStyle(isOn ? Color.white : Theme.accent)
                    }
                }
                .frame(width: size, height: size)
                Text(title)
                    .font(.subheadline).foregroundStyle(Color.primary)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .opacity(isEnabled || isBusy ? 1 : 0.4)
            .contentShape(Rectangle())
        }
        // Not the row's own style: with it a touch anywhere would press all three.
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(tr(isOn ? "common.on" : "common.off"))
    }
}
