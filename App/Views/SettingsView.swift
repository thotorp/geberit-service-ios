import SwiftUI
import ToiletKit

struct SettingsView: View {
    private struct Wanted: Equatable {
        let settings: [Setting]
        let profile: UserProfile
    }

    @EnvironmentObject private var store: ToiletStore
    @AppStorage(Look.key) private var look = Look.phone

    var body: some View {
        List {
            if store.settingsToShow.isEmpty {
                Text(store.identification.value == nil
                    ? tr("settings.notReadYet")
                    : tr("settings.none"))
            } else {
                Section {
                    Picker(tr("settings.whose"), selection: $store.profile) {
                        ForEach(UserProfile.allCases, id: \.self) { Text(name(of: $0)).tag($0) }
                    }
                    .disabled(store.savingSetting != nil)
                }
                Section {
                    group(tr("part.analShower"), [
                        .slider(.profile(.waterTemperature), tr("part.waterTemperature")),
                        .slider(.profile(.analPosition), tr("setting.position")),
                        .slider(.profile(.analPressure), tr("setting.pressure")),
                        .toggle(.profile(.oscillation), tr("setting.oscillation")),
                        .toggle(.profile(.systemFlush), tr("setting.systemFlush")),
                        .toggle(.profile(.waterHeating), tr("setting.waterHeating"))
                    ], isOpen: Example.isShown)
                    group(tr("part.ladyShower"), [
                        .slider(.profile(.ladyPosition), tr("setting.position")),
                        .slider(.profile(.ladyPressure), tr("setting.pressure"))
                    ])
                    group(tr("part.dryer"), [
                        .toggle(.profile(.dryer), tr("setting.dryerAfter")),
                        .slider(.profile(.dryerTemperature), tr("setting.dryerTemperature")),
                        .slider(.profile(.dryerFanPower), tr("setting.dryerFan"))
                    ])
                    if store.has(.light) { DisclosureGroup(tr("part.light")) { LightSettings() } }
                    group(tr("part.odour"), [
                        .toggle(.profile(.odourExtraction), tr("part.odour")),
                        .toggle(.common(.odourRunOn), tr("setting.odourRunOn"))
                    ])
                    group(tr("part.lid"), [
                        .toggle(.common(.lidOpensByItself), tr("setting.lidOpens")),
                        .toggle(.common(.lidClosesByItself), tr("setting.lidCloses")),
                        .slider(.common(.lidSensorRange), tr("setting.lidRange"))
                    ])
                    group(tr("part.seatHeating"), [
                        .toggle(.profile(.seatHeating), tr("part.seatHeating")),
                        .slider(.profile(.seatTemperature), tr("setting.seatTemperature"))
                    ])
                } footer: {
                    Text(tr("settings.note"))
                }
            }
            Section {
                Picker(tr("look.title"), selection: $look) {
                    ForEach(Look.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        }
        .navigationTitle(tr("settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: Wanted(settings: store.settingsToShow, profile: store.profile)) {
            await store.readSettings(store.settingsToShow)
        }
        .onChange(of: look) { look.apply() }
        .message($store.settingMessage)
    }

    private func name(of profile: UserProfile) -> String {
        profile == .basic ? tr("settings.basic") : tr("statistics.profile", "\(profile.rawValue)")
    }

    /// One of the kinds of line below.
    fileprivate enum Line: Identifiable {
        case slider(Setting, String)
        case toggle(Setting, String)

        var id: Setting { setting }
        var setting: Setting {
            switch self {
            case .slider(let setting, _), .toggle(let setting, _): return setting
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ all: [Line], isOpen: Bool = false) -> some View {
        let lines = all.filter { store.settingsToShow.contains($0.setting) }
        if !lines.isEmpty {
            SettingsGroup(title: title, isOpen: isOpen) {
                ForEach(lines) { line in
                    switch line {
                    case .slider(let setting, let title): SettingSlider(setting: setting, title: title)
                    case .toggle(let setting, let title): SettingToggle(setting: setting, title: title)
                    }
                }
            }
        }
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    @State var isOpen: Bool
    @ViewBuilder let content: () -> Content

    var body: some View { DisclosureGroup(title, isExpanded: $isOpen, content: content) }
}

/// The line while a value is being read, or when it cannot be.
private struct MissingSetting: View {
    @EnvironmentObject private var store: ToiletStore
    let setting: Setting
    let title: String

    var body: some View {
        switch store.setting(setting) {
        case .failed(let reason):
            LabeledContent(title) {
                Button(tr("common.tryAgain")) { Task { await store.readSettingAgain(setting) } }
            }
            Text(reason).font(.footnote).foregroundStyle(.orange)
        case let reading:
            ReadingRow(title, reading) { "\($0)" }
        }
    }
}

private struct SettingToggle: View {
    @EnvironmentObject private var store: ToiletStore
    let setting: Setting
    let title: String

    var body: some View {
        if let value = store.setting(setting).value {
            Toggle(title, isOn: Binding(
                get: { value != 0 },
                set: { isOn in Task { await store.save(setting, isOn ? 1 : 0) } }
            ))
            .disabled(store.savingSetting != nil)
        } else {
            MissingSetting(setting: setting, title: title)
        }
    }
}

private struct SettingSlider: View {
    @EnvironmentObject private var store: ToiletStore
    let setting: Setting
    let title: String

    var body: some View {
        if let value = store.setting(setting).value {
            StepSlider(title: title, value: value, maximum: setting.maximum) { await store.save(setting, $0) }
                .disabled(store.savingSetting != nil)
        } else {
            MissingSetting(setting: setting, title: title)
        }
    }
}

private struct LightSettings: View {
    private enum Mode: CaseIterable {
        case off, on, automatic, scheduled
    }

    @EnvironmentObject private var store: ToiletStore

    private static let colours: [(String, Color)] = [
        (tr("colour.blue"), .blue), (tr("colour.turquoise"), .cyan), (tr("colour.magenta"), .pink),
        (tr("colour.orange"), .orange), (tr("colour.yellow"), .yellow),
        (tr("colour.warmWhite"), Color(red: 1, green: 0.86, blue: 0.65)), (tr("colour.white"), .white)
    ]

    var body: some View {
        if let mode {
            Picker(tr("light.mode"), selection: Binding(get: { mode }, set: { new in Task { await change(to: new) } })) {
                ForEach(modes, id: \.self) { Text(name($0)).tag($0) }
            }
            .disabled(store.savingSetting != nil)
            if mode == .scheduled {
                LightWindowRow(title: tr("light.first"), start: .firstStart, end: .firstEnd)
                LightWindowRow(title: tr("light.second"), start: .secondStart, end: .secondEnd)
                Text(tr("light.clock"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            MissingSetting(setting: .common(.lightMode), title: tr("light.mode"))
        }
        if let colour = value(.common(.lightColour)) {
            VStack(alignment: .leading, spacing: 10) {
                LabeledContent(tr("light.colour"), value: Self.colours[min(colour, Self.colours.count - 1)].0)
                HStack {
                    ForEach(Array(Self.colours.enumerated()), id: \.offset) { index, item in
                        Button { Task { await store.save(.common(.lightColour), index) } } label: {
                            Circle().fill(item.1).frame(width: 28, height: 28)
                                .overlay(Circle().stroke(Color.secondary.opacity(0.5)))
                                .padding(4)
                                .overlay(Circle().stroke(Theme.accent, lineWidth: index == colour ? 3 : 0))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(item.0)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .disabled(store.savingSetting != nil)
        } else {
            MissingSetting(setting: .common(.lightColour), title: tr("light.colour"))
        }
        SettingSlider(setting: .common(.lightBrightness), title: tr("light.brightness"))
    }

    private func value(_ setting: Setting) -> Int? { store.setting(setting).value }

    private var modes: [Mode] {
        store.has(.lightSchedule) ? Mode.allCases : [.off, .on, .automatic]
    }

    /// The Sela has a light sensor and calls this automatic.
    private func name(_ mode: Mode) -> String {
        switch mode {
        case .off: return tr("common.off")
        case .on: return tr("common.on")
        case .automatic: return store.has(.lightSchedule) ? tr("light.automatic") : tr("light.approach")
        case .scheduled: return tr("light.scheduled")
        }
    }

    private var mode: Mode? {
        switch value(.common(.lightMode)) {
        case 0: return .off
        case 1: return .on
        case 2:
            guard store.has(.lightSchedule) else { return .automatic }
            let windows = LightWindow.allCases.map { value(.lightWindow($0)) }
            guard !windows.contains(nil) else { return nil }
            return windows.contains { $0 != LightWindow.off } ? .scheduled : .automatic
        default: return nil
        }
    }

    private func change(to mode: Mode) async {
        if store.has(.lightSchedule) {
            for window in LightWindow.allCases {
                let wanted = mode == .scheduled ? window.proposal : LightWindow.off
                guard await store.save(.lightWindow(window), wanted) else { return }
            }
        }
        let number = mode == .off ? 0 : mode == .on ? 1 : 2
        await store.save(.common(.lightMode), number)
    }
}

private struct LightWindowRow: View {
    @EnvironmentObject private var store: ToiletStore
    let title: String
    let start: LightWindow
    let end: LightWindow

    var body: some View {
        if minutes(start) == LightWindow.off || minutes(end) == LightWindow.off {
            LabeledContent(title) {
                Button(tr("common.turnOn")) { Task { await set(start, start.proposal); await set(end, end.proposal) } }
            }
        } else {
            VStack(alignment: .leading) {
                HStack {
                    Text(title)
                    Spacer()
                    Button(tr("common.turnOff")) {
                        Task { await set(start, LightWindow.off); await set(end, LightWindow.off) }
                    }
                    .buttonStyle(.borderless)
                }
                picker(tr("light.from"), start)
                picker(tr("light.to"), end)
            }
            .disabled(store.savingSetting != nil)
        }
    }

    private func minutes(_ window: LightWindow) -> Int { store.setting(.lightWindow(window)).value ?? LightWindow.off }

    private func set(_ window: LightWindow, _ value: Int) async { await store.save(.lightWindow(window), value) }

    /// A menu of quarters, not a wheel: every change goes to the toilet.
    private func picker(_ title: String, _ window: LightWindow) -> some View {
        let now = minutes(window)
        let choices = Set(stride(from: 0, to: 1440, by: 15)).union([now]).sorted()
        return Picker(title, selection: Binding(get: { now }, set: { new in Task { await set(window, new) } })) {
            ForEach(choices, id: \.self) { Text(String(format: "%02d:%02d", $0 / 60, $0 % 60)).tag($0) }
        }
    }
}
