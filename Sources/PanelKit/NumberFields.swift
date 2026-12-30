import SwiftUI

/// A readout that turns into a text field when clicked. Return or clicking
/// elsewhere submits the number, Escape cancels.
private struct NumberEntry<Label: View>: View {
  let title: String
  let text: String
  let submit: (Double) -> Void
  @ViewBuilder let label: Label
  @State private var draft: String?
  @FocusState private var editing: Bool

  var body: some View {
    ZStack {
      if draft != nil {
        TextField(title, text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
          .labelsHidden()
          .focused($editing)
          .onAppear { editing = true }
      } else {
        Button {
          draft = text
        } label: {
          label
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(text)
      }
    }
    .onSubmit {
      commit()
      editing = false
    }
    .onChange(of: editing) { _, active in if !active { commit() } }
    .onExitCommand {
      draft = nil
      editing = false
    }
  }

  private func commit() {
    // An unchanged draft is rounded for display, so submitting it could change the value.
    if let draft, draft != text, let value = Double(draft), value.isFinite { submit(value) }
    draft = nil
  }
}

/// An editable segment display. Ignores numbers outside the range.
public struct EditableDisplay: View {
  private let title: String
  private let value: Double
  private let range: ClosedRange<Double>
  private let set: (Double) -> Void

  public init(
    title: String, value: Double, range: ClosedRange<Double>, set: @escaping (Double) -> Void
  ) {
    self.title = title
    self.value = value
    self.range = range
    self.set = set
  }

  public var body: some View {
    NumberEntry(title: title, text: number(value)) {
      if range.contains($0) { set($0) }
    } label: {
      Digits(number(value), height: 19)
    }
    .frame(width: 90, height: 30)
  }
}

/// A compact editable value with three decimals. Limits numbers to the range.
public struct NumberSlot: View {
  @Binding private var value: Double
  private let range: ClosedRange<Double>
  private let title: String

  public init(value: Binding<Double>, range: ClosedRange<Double>, title: String) {
    _value = value
    self.range = range
    self.title = title
  }

  public var body: some View {
    let text = String(format: "%.3f", value)
    ZStack {
      RoundedRectangle(cornerRadius: 3).fill(.black.opacity(0.64))
      NumberEntry(title: title, text: text) {
        value = $0.clamped(to: range)
      } label: {
        Text(text)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .contentShape(Rectangle())
      }
      .textFieldStyle(.plain)
      .multilineTextAlignment(.center)
    }
    .font(.system(size: 10, weight: .medium, design: .monospaced))
    .frame(maxWidth: .infinity)
    .frame(height: 18)
  }
}
