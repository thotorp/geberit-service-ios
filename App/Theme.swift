import SwiftUI
import UIKit

enum Theme {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.30, green: 0.72, blue: 0.78, alpha: 1)
            : UIColor(red: 0.05, green: 0.44, blue: 0.50, alpha: 1)
    })
    /// Under white text, so as dark in both looks.
    static let button = Color(red: 0.05, green: 0.44, blue: 0.50)
    static let fault = Color(uiColor: .systemRed)
}

/// A line with a name and a value, or what went wrong. Nothing at all when the toilet lacks it.
struct ReadingRow<Value>: View {
    let title: String
    let reading: Reading<Value>
    let text: (Value) -> String

    init(_ title: String, _ reading: Reading<Value>, text: @escaping (Value) -> String) {
        self.title = title
        self.reading = reading
        self.text = text
    }

    var body: some View {
        if case .absent = reading {
            EmptyView()
        } else {
            LabeledContent(title) { ReadingText(reading: reading, text: text) }
        }
    }
}

struct ReadingText<Value>: View {
    let reading: Reading<Value>
    let text: (Value) -> String

    var body: some View {
        switch reading {
        case .value(let value): Text(text(value))
        case .failed(let reason): Text(reason).foregroundStyle(.orange)
        case .absent: Text(tr("common.notPresent"))
        case .notRead, .loading: ProgressView()
        }
    }
}

/// The wide button of a page.
struct MainButton: View {
    let title: String
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                if isBusy { ProgressView().tint(.white) }
                Text(title).fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.button)
        .disabled(isBusy)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
}

/// A slider with whole steps, from 0 to the maximum.
struct StepSlider: View {
    let title: String
    /// What the toilet has.
    let value: Int
    let maximum: Int
    var hasButtons = true
    let save: (Int) async -> Void
    /// Where the finger is, until the toilet has the value.
    @State private var draft: Double?

    var body: some View {
        let shown = draft ?? Double(value)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(text(Int(shown))).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 14) {
                if hasButtons { stepButton("minus", value - 1) }
                Slider(
                    value: Binding(get: { shown }, set: { draft = $0.rounded() }),
                    in: 0...Double(maximum),
                    step: 1
                ) { isMoving in
                    if !isMoving, let draft { store(Int(draft)) }
                }
                .accessibilityLabel(title)
                .accessibilityValue(text(Int(shown)))
                if hasButtons { stepButton("plus", value + 1) }
            }
        }
    }

    private func stepButton(_ icon: String, _ value: Int) -> some View {
        Button { store(value) } label: { Image(systemName: icon).frame(width: 28, height: 28) }
            .buttonStyle(.borderless)
            .disabled(!(0...maximum).contains(value))
            .accessibilityLabel(tr(icon == "plus" ? "setting.up" : "setting.down", title))
    }

    /// Five steps count from 1, as on the remote control. A temperature of 0 is off.
    private func text(_ value: Int) -> String {
        guard maximum == 5 else { return "\(value + 1)" }
        return value == 0 ? tr("common.off") : "\(value)"
    }

    private func store(_ value: Int) {
        draft = Double(value)
        Task {
            await save(value)
            draft = nil
        }
    }
}

extension View {
    /// Shows a text until it is closed.
    func message(_ text: Binding<String?>) -> some View {
        alert(
            text.wrappedValue ?? "",
            isPresented: Binding(get: { text.wrappedValue != nil }, set: { if !$0 { text.wrappedValue = nil } })
        ) { Button(tr("common.ok"), role: .cancel) {} }
    }

    /// The phone must not lock itself in the middle of work at the toilet: then the link is let go.
    func keepsScreenOn() -> some View {
        onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
