import PulsoCore
import SwiftUI

/// Vertical category bars, largest first, that scroll sideways.
struct HomeChart: View {
    let bars: [CategoryBar]
    let categories: CategoryLookup
    /// Category tints and budget outlines (advanced mode).
    let isColored: Bool
    let selection: CategoryID?
    let onTap: (CategoryID) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Bars grow from the bottom the first time they appear.
    @State private var hasGrown = false

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(bars) { bar in
                    let category = categories[bar.categoryID]
                    Button { onTap(bar.categoryID) } label: {
                        HomeBar(
                            bar: bar,
                            category: category,
                            isColored: isColored,
                            isGrown: hasGrown || reduceMotion,
                            isSelected: selection == bar.categoryID
                        )
                    }
                    .buttonStyle(PressScaleStyle())
                    .opacity(selection == nil || selection == bar.categoryID ? 1 : 0.7)
                    .accessibilityLabel(Text(verbatim: spoken(bar, category: category)))
                    .accessibilityInputLabels([Text(verbatim: category.name)])
                    .accessibilityShowsLargeContentViewer {
                        Text(verbatim: category.emoji + " " + category.name + "\n" + MoneyFormatter.spacedString(bar.amount))
                    }
                    .accessibilityHint(
                        selection == bar.categoryID
                            ? Text("Muestra todos los movimientos") : Text("Muestra solo esta categoría")
                    )
                    .accessibilityAddTraits(selection == bar.categoryID ? .isSelected : [])
                }
            }
            .frame(height: HomeBar.tallest, alignment: .bottom)
            .padding(.horizontal, Theme.contentMargin)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        // Labels must fit an 80 pt bar.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.2), value: bars)
        .onAppear {
            guard !hasGrown else { return }
            if reduceMotion {
                hasGrown = true
            } else {
                withAnimation(.spring(duration: 0.7, bounce: 0.25)) { hasGrown = true }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Por categoría"))
    }

    /// "Servicios, 1.160.000 pesos, 116 % del presupuesto"
    private func spoken(_ bar: CategoryBar, category: SpendingCategory) -> String {
        var text = category.name + ", " + MoneyFormatter.spokenString(bar.amount)
        if isColored, let percent = bar.percentOfLimit {
            text += ", " + String(localized: "\(String(percent)) % del presupuesto")
        }
        return text
    }
}

private struct HomeBar: View {
    static let tallest: CGFloat = 306
    private static let width: CGFloat = 80
    private static let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    let bar: CategoryBar
    let category: SpendingCategory
    let isColored: Bool
    let isGrown: Bool
    let isSelected: Bool

    @ScaledMetric(relativeTo: .caption) private var shortest: CGFloat = 47
    /// Below this height only one line fits.
    @ScaledMetric(relativeTo: .caption) private var compactBelow: CGFloat = 90

    var body: some View {
        let fullHeight = length(bar.amountFraction)
        let height = isGrown ? fullHeight : shortest
        let limitHeight = isColored ? bar.limitFraction.map { isGrown ? length($0) : shortest } : nil
        ZStack(alignment: .bottom) {
            if let limitHeight, !bar.isOverLimit {
                outline(Theme.inkTertiary, height: limitHeight)
            }
            Self.shape
                .fill(isColored ? Theme.tint(category.colorHex) : Theme.fill)
                .strokeBorder(isSelected ? Theme.ink : .clear, lineWidth: 2)
                .frame(height: height)
            if let limitHeight, bar.isOverLimit {
                outline(Theme.inkOnTint.opacity(0.65), height: limitHeight)
            }
            Group {
                if fullHeight < compactBelow {
                    compactLabel.frame(height: shortest)
                } else {
                    fullLabel.padding(.bottom, 16)
                }
            }
            .opacity(isGrown ? 1 : 0)
        }
        .frame(width: Self.width)
        .contentShape(Self.shape)
    }

    private func length(_ fraction: Double) -> CGFloat {
        max(shortest, Self.tallest * fraction)
    }

    private func outline(_ color: Color, height: CGFloat) -> some View {
        Self.shape
            .strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            .frame(height: height)
    }

    private var amountText: some View {
        Text(verbatim: MoneyFormatter.barString(bar.amount))
            .font(Theme.font(14, .bold, relativeTo: .caption))
            .foregroundStyle(isColored ? Theme.inkOnTint : Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var fullLabel: some View {
        VStack(spacing: 0) {
            Text(verbatim: category.emoji)
                .font(.system(size: 22))
                .padding(.bottom, 4)
            amountText
            if isColored, let percent = bar.percentOfLimit {
                Text(verbatim: "\(percent)%")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.inkSecondaryOnTint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, -3)
            }
        }
        .padding(.horizontal, 6)
    }

    private var compactLabel: some View {
        HStack(spacing: 4) {
            Text(verbatim: category.emoji).font(.system(size: 14))
            amountText
        }
        .padding(.horizontal, 6)
    }
}
