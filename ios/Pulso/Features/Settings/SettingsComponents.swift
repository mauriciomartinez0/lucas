import PulsoCore
import SwiftUI
import UIKit

// Building blocks of the settings, lists and onboarding sheets (docs/design/SPEC.md §3.4).

// MARK: - Pages

/// A page pushed inside the settings sheet: back circle, title and optional actions over the content.
struct SettingsPage<Actions: View, Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                OutlinedCircleButton(systemImage: "chevron.left", label: "Volver") { dismiss() }
                Text(title)
                    .font(Theme.title)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                actions
            }
            .padding(.horizontal, Theme.contentMargin - 6)
            .padding(.top, 20)
            .padding(.bottom, 8)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Theme.surface.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension SettingsPage where Actions == EmptyView {
    init(title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(title: title, actions: { EmptyView() }, content: content)
    }
}

/// Keeps the edge swipe that goes back, which UIKit turns off when the navigation bar is hidden.
/// Place it once, in the root page of a `NavigationStack`.
struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let navigationController else { return false }
            return navigationController.viewControllers.count > 1 && navigationController.transitionCoordinator == nil
        }
    }
}

extension View {
    /// White sheet with the large corners of the design.
    func settingsSheetStyle() -> some View {
        presentationBackground(Theme.surface)
            .presentationCornerRadius(36)
    }

    /// Row of a plain `List` without separators, aligned with the sheet header.
    func sheetListRow() -> some View {
        listRowInsets(EdgeInsets(top: 10, leading: Theme.contentMargin, bottom: 10, trailing: Theme.contentMargin))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// Plain `List` on the sheet's own background.
    func sheetListStyle() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, Theme.control)
    }

    /// Up and down for VoiceOver, the counterpart of dragging a row.
    @ViewBuilder
    func moveActions(up: (() -> Void)?, down: (() -> Void)?) -> some View {
        switch (up, down) {
        case (let up?, let down?):
            accessibilityAction(named: Text("Subir"), up).accessibilityAction(named: Text("Bajar"), down)
        case (let up?, nil):
            accessibilityAction(named: Text("Subir"), up)
        case (nil, let down?):
            accessibilityAction(named: Text("Bajar"), down)
        case (nil, nil):
            self
        }
    }
}

// MARK: - Rows

/// Emoji circle, bold title, gray subtitle and something at the end.
struct SettingsRow<Trailing: View>: View {
    let emoji: String
    var tint: Color = Theme.fill
    let title: Text
    var titleColor: Color = Theme.ink
    var subtitle: Text?
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 19))
        HStack(spacing: 12) {
            layout {
                EmojiCircle(emoji: emoji, tint: tint)
                VStack(alignment: .leading, spacing: 1) {
                    title
                        .font(Theme.bodyBold)
                        .foregroundStyle(titleColor)
                    if let subtitle {
                        subtitle
                            .font(Theme.font(13, relativeTo: .footnote))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension SettingsRow where Trailing == EmptyView {
    init(emoji: String, tint: Color = Theme.fill, title: Text, titleColor: Color = Theme.ink, subtitle: Text? = nil) {
        self.init(emoji: emoji, tint: tint, title: title, titleColor: titleColor, subtitle: subtitle) { EmptyView() }
    }
}

/// "›" at the end of a row that opens something.
struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.inkTertiary)
            .accessibilityHidden(true)
    }
}

/// Handle of a row that can be dragged. VoiceOver uses `moveActions` instead.
struct DragHandle: View {
    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.inkTertiary)
            .frame(width: 28, height: Theme.control)
            .accessibilityHidden(true)
    }
}

enum MovementCount {
    /// "1 movimiento", "12 movimientos", "Sin movimientos".
    static func text(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "Sin movimientos")
        case 1: String(localized: "1 movimiento")
        default: String(localized: "\(count) movimientos")
        }
    }
}

// MARK: - Form pieces

/// Dark capsule at the bottom of editors and the introduction.
struct SettingsPrimaryButton: View {
    let title: LocalizedStringKey
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.bodyBold)
                .foregroundStyle(isEnabled ? Theme.background : Theme.inkSecondary)
                .padding(.vertical, 8)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Capsule().fill(isEnabled ? Theme.primaryButton : Theme.fill))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!isEnabled)
    }
}

/// Text-only button for deleting.
struct SettingsDeleteButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Text(title)
                .font(Theme.bodyBold)
                .foregroundStyle(Theme.negativeText)
                .frame(maxWidth: .infinity, minHeight: Theme.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// Small gray heading and its content.
struct SettingsField<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Theme.font(13, .semibold, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Name field on gray, cut at `maxLength`.
struct SettingsNameField: View {
    let placeholder: LocalizedStringKey
    @Binding var text: String
    let maxLength: Int

    var body: some View {
        TextField(text: $text, prompt: Text(placeholder).foregroundStyle(Theme.inkSecondary)) { Text("Nombre") }
            .font(Theme.bodyBold)
            .foregroundStyle(Theme.ink)
            .textInputAutocapitalization(.sentences)
            .submitLabel(.done)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.fill))
            .onChange(of: text) { _, newValue in
                if newValue.count > maxLength { text = String(newValue.prefix(maxLength)) }
            }
    }
}

/// "$ 120.000" in large type, grouped while typing.
struct SettingsAmountField: View {
    let label: LocalizedStringKey
    @Binding var amount: Money
    @State private var text = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: "$")
                .foregroundStyle(amount.isZero ? Theme.inkTertiary : Theme.ink)
                .accessibilityHidden(true)
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .foregroundStyle(Theme.ink)
                .accessibilityLabel(Text(label))
                .accessibilityValue(Text(verbatim: MoneyFormatter.spokenString(amount)))
        }
        .font(Theme.font(28, .bold, relativeTo: .title))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(minHeight: Theme.control)
        .onChange(of: text) { _, typed in
            let input = Self.parse(typed)
            let display = Self.display(input)
            if text != display { text = display }
            if amount != input.money { amount = input.money }
        }
        .onChange(of: amount, initial: true) { _, value in
            // Only when it changes from outside: "45,": and "45" are the same amount.
            if Self.parse(text).money != value { text = Self.display(AmountInput(value)) }
        }
    }

    private static func display(_ input: AmountInput) -> String {
        input.isEmpty ? "" : String(input.displayString.dropFirst())
    }

    /// Dots group thousands, except one just typed at the end: some keyboards have "." as decimal key.
    private static func parse(_ text: String) -> AmountInput {
        var input = AmountInput()
        for (offset, character) in text.enumerated() {
            if let digit = character.wholeNumberValue, (0...9).contains(digit) {
                input.append(digit: digit)
            } else if character == "," || (character == "." && offset == text.count - 1) {
                input.appendDecimalSeparator()
            }
        }
        return input
    }
}

/// Suggested emoji plus a field that accepts any other one.
struct EmojiPickerGrid: View {
    @Binding var emoji: String
    var options = CategoryStyleOptions.emoji
    @State private var typed = ""

    private let columns = [GridItem(.adaptive(minimum: Theme.control), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(options, id: \.self) { option in
                    let isSelected = option == emoji
                    Button {
                        emoji = option
                    } label: {
                        Text(verbatim: option)
                            .font(.system(size: 24))
                            .frame(width: Theme.control, height: Theme.control)
                            .background(Circle().fill(isSelected ? Theme.fill : .clear))
                            .overlay { if isSelected { Circle().strokeBorder(Theme.ink, lineWidth: 2) } }
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            TextField(
                text: $typed,
                prompt: Text("O escribe cualquier otro emoji").foregroundStyle(Theme.inkSecondary)
            ) { Text("Otro emoji") }
                .font(Theme.body)
                .autocorrectionDisabled()
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: Theme.control)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.fill))
                .onChange(of: typed) { _, newValue in
                    guard !newValue.isEmpty else { return }
                    if let value = CategoryStyleOptions.singleEmoji(in: newValue) { emoji = value }
                    typed = ""
                }
        }
    }
}

/// Options of a form, two per row; the chosen one is dark.
struct SettingsChoiceGrid<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let title: (Option) -> String
    let onSelect: (Option) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { onSelect(option) } label: {
                    Text(verbatim: title(option))
                        .font(Theme.font(14, .bold, relativeTo: .subheadline))
                        .foregroundStyle(isSelected ? Theme.background : Theme.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: Theme.control)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isSelected ? Theme.primaryButton : Theme.fill))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// Pastel swatches with names for VoiceOver.
struct TintPickerGrid: View {
    @Binding var colorHex: String

    private let columns = [GridItem(.adaptive(minimum: Theme.control), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(CategoryStyleOptions.swatches) { swatch in
                let isSelected = swatch.hex.caseInsensitiveCompare(colorHex) == .orderedSame
                Button {
                    colorHex = swatch.hex
                } label: {
                    Circle()
                        .fill(Theme.tint(swatch.hex))
                        .overlay {
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Theme.inkOnTint)
                            }
                        }
                        .padding(4)
                        .overlay { if isSelected { Circle().strokeBorder(Theme.ink, lineWidth: 2) } }
                        .frame(width: Theme.control, height: Theme.control)
                        .contentShape(Circle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(Text(verbatim: swatch.name))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// Large circle that shows how the emoji and tint look.
struct StylePreview: View {
    let emoji: String
    var tint: Color = Theme.fill

    var body: some View {
        EmojiCircle(emoji: emoji, tint: tint, size: 96)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }
}

/// Body of an editor sheet: header, scrolling fields and the save button always visible.
struct EditorSheet<Content: View>: View {
    let title: LocalizedStringKey
    let canSave: Bool
    let onSave: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: title) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    content
                }
                .padding(.horizontal, Theme.contentMargin)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) {
            SettingsPrimaryButton(title: "Guardar", isEnabled: canSave, action: onSave)
                .padding(.horizontal, Theme.contentMargin)
                .padding(.vertical, 12)
                .background(Theme.surface)
        }
        .saveFailureAlert()
        .settingsSheetStyle()
    }
}
