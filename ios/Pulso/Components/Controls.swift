import PulsoCore
import SwiftUI

// Controls shared by several screens (docs/design/SPEC.md §3). They take plain values.

/// Tells VoiceOver users about a change they can't see.
@MainActor
enum Announcer {
    /// High priority: it is not cut off by the focus moving or a sheet closing at the same time.
    static func post(_ text: String) {
        var announcement = AttributedString(text)
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }
}

/// White round button that floats over the content (calendar, settings, close).
struct FloatingCircleButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: Theme.control, height: Theme.control)
                .background(FloatingSurface(Circle()))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(Text(label))
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: systemImage) }
    }
}

/// Shrinks slightly while pressed.
struct PressScaleStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// Bold title, optional outlined actions and a gray close button: the top of every sheet.
struct SheetHeader<Actions: View>: View {
    let title: LocalizedStringKey
    let onClose: () -> Void
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .font(Theme.title)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            actions
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Theme.fill))
                    .frame(width: Theme.control, height: Theme.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(Text("Cerrar"))
        }
        .padding(.leading, Theme.contentMargin)
        .padding(.trailing, Theme.contentMargin - 6)
        .padding(.top, 20)
    }
}

extension SheetHeader where Actions == EmptyView {
    init(title: LocalizedStringKey, onClose: @escaping () -> Void) {
        self.init(title: title, onClose: onClose) { EmptyView() }
    }
}

/// Outlined round button for sheet headers ("+", pencil).
struct OutlinedCircleButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 32, height: 32)
                .overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1))
                .frame(width: Theme.control, height: Theme.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(Text(label))
    }
}

/// "#cine" on gray.
struct TagPill: View {
    let tag: String

    var body: some View {
        Text(verbatim: Tags.display(tag))
            .font(Theme.caption)
            .foregroundStyle(Theme.inkSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(Theme.fill))
            .lineLimit(1)
    }
}

/// Green "+" or coral "−" badge.
struct SignBadge: View {
    let isPositive: Bool
    var size: CGFloat = 12

    var body: some View {
        Image(systemName: isPositive ? "plus.circle.fill" : "minus.circle.fill")
            .font(.system(size: size, weight: .bold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, isPositive ? Theme.green : Theme.coral)
            .accessibilityHidden(true)
    }
}

/// Emoji circle, category, title, tags and amount: rows of the home list, recurring list and banner.
struct MovementRow: View {
    let category: SpendingCategory
    let title: String?
    var tags: [String] = []
    let amount: Money
    let kind: TransactionKind
    /// Advanced mode: show "-" or "+" before the amount.
    var showsSign = false
    /// Small ⟳ badge on the emoji.
    var isRecurring = false
    /// Shown next to the category when the user has several accounts.
    var accountName: String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 19))
        layout {
            EmojiCircle(category)
                .overlay(alignment: .bottomTrailing) {
                    if isRecurring {
                        Image(systemName: "repeat")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 22, height: 22)
                            .background(FloatingSurface(Circle()))
                            .offset(x: 3, y: 3)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                if let caption {
                    Text(verbatim: caption)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.inkSecondary)
                }
                Text(verbatim: title ?? category.name)
                    .font(Theme.bodyBold)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                if !tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(tags.prefix(2), id: \.self) { TagPill(tag: $0) }
                        if tags.count > 2 {
                            Text(verbatim: "+\(tags.count - 2)").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                    .padding(.top, 3)
                }
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            AmountPill(amount: amount, kind: kind, showsSign: showsSign)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
        .accessibilityInputLabels([Text(verbatim: title ?? category.name)])
    }

    /// "Restaurantes · Nu"
    private var caption: String? {
        let parts = [title == nil ? nil : category.name, accountName].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [title, category.name, accountName].compactMap(\.self)
        parts.append((kind == .income ? String(localized: "Ingreso") + ", " : "") + MoneyFormatter.spokenString(amount))
        if !tags.isEmpty { parts.append(tags.map(Tags.display).joined(separator: ", ")) }
        if isRecurring { parts.append(String(localized: "Se repite")) }
        return parts.joined(separator: ", ")
    }
}

/// "$ 70.000" on gray; in advanced mode with a small sign.
struct AmountPill: View {
    let amount: Money
    let kind: TransactionKind
    var showsSign = false

    var body: some View {
        HStack(spacing: 5) {
            if showsSign {
                Text(verbatim: kind == .income ? "+" : "-")
                    .font(Theme.captionBold)
                    .foregroundStyle(kind == .income ? Theme.green : Theme.ink)
                    .frame(width: 15, height: 15)
                    .background(Circle().fill(Theme.surface))
            }
            Text(verbatim: MoneyFormatter.spacedString(amount))
                .font(Theme.bodyBold)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
        }
        .padding(.leading, showsSign ? 6 : 9)
        .padding(.trailing, 9)
        .padding(.vertical, 2)
        .background(Capsule().fill(Theme.fill))
    }
}

/// Centered emoji, title and message for lists without content.
struct EmptyState: View {
    let emoji: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        VStack(spacing: 8) {
            EmojiCircle(emoji: emoji, size: 72)
                .padding(.bottom, 6)
            Text(title).font(Theme.font(18, .bold)).foregroundStyle(Theme.ink)
            Text(message).font(Theme.font(15)).foregroundStyle(Theme.inkSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}
