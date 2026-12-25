import PulsoCore
import SwiftUI

/// Turns what a text field holds into an `AmountInput`, so the amount is grouped while typing
/// ("45900" → "45.900") and follows the keypad rules (two decimals, maximum amount).
enum AmountText {
    /// Text for the field: "" when nothing was typed, otherwise "45.900" or "45.900,5".
    static func display(_ input: AmountInput) -> String {
        input.isEmpty ? "" : String(input.displayString.dropFirst())
    }

    /// `nil` if `text` goes over the maximum amount.
    static func input(from text: String, previous: AmountInput) -> AmountInput? {
        var text = text
        let shown = display(previous)
        if text == shown + "." {
            // The decimal pad shows "." when the iPhone's region uses it as decimal separator.
            text = shown + ","
        } else if text.count > shown.count + 1, !text.contains(","),
                  let dot = text.lastIndex(of: "."), (1...2).contains(text.distance(from: dot, to: text.endIndex) - 1) {
            // Pasted "45900.50".
            text.replaceSubrange(dot...dot, with: ",")
        } else if text.count > shown.count + 1, text.contains(/^\$?\s?\d{1,3}(,\d{3})+(\.\d{1,2})?$/) {
            // Pasted "15,000" or "15,000.50".
            text = text.replacing(",", with: "").replacing(".", with: ",")
        }
        var result = AmountInput()
        for character in text {
            if character == "," {
                result.appendDecimalSeparator()
            } else if character.isASCII, let digit = character.wholeNumberValue {
                if result.append(digit: digit) == .maxReached { return nil }
            }
        }
        return result
    }
}

/// "$" and a decimal-pad field that groups thousands while typing.
struct AmountField<Field: Hashable>: View {
    @Binding var input: AmountInput
    let focus: FocusState<Field?>.Binding
    let field: Field
    var onMaxReached: () -> Void = {}

    @State private var text = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(verbatim: "$")
                .foregroundStyle(input.isEmpty ? Theme.inkTertiary : Theme.ink)
                .accessibilityHidden(true)
            TextField(text: $text, prompt: Text(verbatim: "0").foregroundStyle(Theme.inkTertiary)) {
                Text("Monto")
            }
            .keyboardType(.decimalPad)
            .focused(focus, equals: field)
            .foregroundStyle(Theme.ink)
            .accessibilityValue(Text(verbatim: input.isEmpty ? "" : MoneyFormatter.spokenString(input.money)))
        }
        .font(Theme.font(28, .bold, relativeTo: .title))
        .lineLimit(1)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = field }
        .onAppear { text = AmountText.display(input) }
        .onChange(of: text) { _, new in
            guard new != AmountText.display(input) else { return }
            if let next = AmountText.input(from: new, previous: input) {
                input = next
            } else {
                onMaxReached()
            }
            // Rewriting the text also leaves the caret at the end.
            let formatted = AmountText.display(input)
            if formatted != new { text = formatted }
        }
        .onChange(of: input) { _, new in
            let formatted = AmountText.display(new)
            if formatted != text { text = formatted }
        }
    }
}

/// Outlined field with the chosen tags as capsules inside. Space, comma or return turns the text
/// into a tag; tapping a capsule removes it.
struct TagField<Field: Hashable>: View {
    @Binding var tags: [String]
    @Binding var text: String
    let focus: FocusState<Field?>.Binding
    let field: Field

    var body: some View {
        HStack(spacing: 8) {
            if !tags.isEmpty {
                ViewThatFits(in: .horizontal) {
                    chips
                    ScrollView(.horizontal, showsIndicators: false) { chips }
                        .defaultScrollAnchor(.trailing)
                }
            }
            TextField(text: $text, prompt: Text("Etiqueta").foregroundStyle(Theme.inkSecondary)) {
                Text("Etiqueta")
            }
            .font(Theme.font(15))
            .foregroundStyle(Theme.ink)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused(focus, equals: field)
            .frame(minWidth: 72)
            .onSubmit {
                guard !text.isEmpty else { return }
                commit()
                focus.wrappedValue = field
            }
            .onChange(of: text) { _, new in
                if new.contains(where: { $0.isWhitespace || $0 == "," }) { commit() }
            }
        }
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.fill)
                .strokeBorder(Theme.ink, lineWidth: 1.5)
        }
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = field }
    }

    private var chips: some View {
        HStack(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                Button { tags.removeAll { $0 == tag } } label: {
                    Text(verbatim: Tags.display(tag))
                        .font(Theme.font(15, .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 9)
                        .frame(minHeight: 34)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.outline))
                        .frame(minHeight: Theme.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(Text(verbatim: Tags.display(tag)))
                .accessibilityHint(Text("Quita la etiqueta"))
            }
        }
    }

    private func commit() {
        tags = TagEditing.adding(text, to: tags)
        text = ""
    }
}

enum TagEditing {
    /// `text` may hold several tags separated by spaces or commas.
    static func adding(_ text: String, to tags: [String]) -> [String] {
        Tags.normalized(tags + text.split { $0.isWhitespace || $0 == "," }.map(String.init))
    }
}

/// Tags used before, as white capsules that scroll sideways.
struct TagSuggestions: View {
    let suggestions: [String]
    let onPick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { tag in
                    Button { onPick(tag) } label: {
                        Text(verbatim: Tags.display(tag))
                            .font(Theme.font(14))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 34)
                            .background(FloatingSurface(Capsule()))
                            .frame(minHeight: Theme.control)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityHint(Text("Agrega la etiqueta"))
                }
            }
            .padding(.horizontal, Theme.margin)
        }
        .scrollClipDisabled()
    }
}

/// A validation problem under its field.
struct FieldError: View {
    let error: ManualEntryError

    var body: some View {
        Label {
            Text(verbatim: error.message)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
        }
        .font(Theme.font(13, .semibold, relativeTo: .footnote))
        .foregroundStyle(Theme.negativeText)
    }
}

extension ManualEntryError {
    var message: String {
        Bundle.main.localizedString(forKey: messageKey, value: defaultMessage, table: nil)
    }
}
