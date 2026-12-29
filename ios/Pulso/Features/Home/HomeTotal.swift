import PulsoCore
import SwiftUI

/// The large number under a caption that says what it counts, with the budget line above and the
/// expenses/income switch below in advanced mode.
struct HomeTotal: View {
    let content: HomeContent
    @Binding var kind: TransactionKind
    let showCurrentMonth: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var amount: Money { content.isAdvanced ? content.balance : content.spent }
    private var isOtherMonth: Bool { !content.isFiltering && content.month != Month(containing: .now) }
    private var budget: BudgetProgress? {
        content.isAdvanced && !content.isSearching ? content.budget : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if isOtherMonth {
                monthPill
                    .padding(.top, 4)
                    .transition(.opacity)
            }
            if let budget {
                budgetLine(budget)
                    .padding(.top, isOtherMonth ? 0 : 16)
            }
            Text(verbatim: caption)
                .font(Theme.caption)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, budget != nil ? 5 : isOtherMonth ? 0 : 16)
                .padding(.bottom, -3)
                .accessibilityHidden(true)  // part of the total's label
            total
            if content.isAdvanced && !content.isSearching {
                HomeKindSwitch(spent: content.spent, income: content.income, selection: $kind)
                    .padding(.top, 3)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.margin)
        .frame(maxWidth: .infinity)
    }

    // MARK: Total

    private var total: some View {
        HStack(spacing: 8) {
            if content.isAdvanced && !amount.isZero {
                SignBadge(isPositive: amount.isPositive, size: 20)
            }
            Text(totalText)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(amount.minorUnits)))
                .animation(reduceMotion ? nil : .spring(duration: 0.45), value: amount)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: caption + ", " + MoneyFormatter.spokenString(amount)))
        .accessibilityAddTraits(.isHeader)
    }

    /// One text, so the number and its symbol shrink together.
    private var totalText: AttributedString {
        var number = AttributedString(MoneyFormatter.numberString(amount).replacingOccurrences(of: "-", with: ""))
        number.swiftUI.font = Theme.font(49, .extraBold, relativeTo: .largeTitle)
        number.swiftUI.foregroundColor = Theme.ink
        // A hair space gives the 2 pt gap.
        var symbol = AttributedString("\u{200A}$")
        symbol.swiftUI.font = Theme.font(30, .light, relativeTo: .largeTitle)
        symbol.swiftUI.foregroundColor = Theme.inkSecondary
        return number + symbol
    }

    /// What the number counts: without it, the month's spend could be taken for the money left.
    private var caption: String {
        if content.isFiltering {
            return content.isAdvanced
                ? String(localized: "Balance de los resultados")
                : String(localized: "Gastado en los resultados")
        }
        let month = SpanishDates.monthName(content.month.month)
        return content.isAdvanced
            ? String(localized: "Balance de \(month)")
            : String(localized: "Gastado en \(month)")
    }

    // MARK: Captions

    /// Only for months other than the current one; tapping it goes back.
    private var monthPill: some View {
        Button(action: showCurrentMonth) {
            HStack(spacing: 6) {
                Text(verbatim: SpanishDates.monthYear(content.month))
                    .font(Theme.captionBold)
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 28)
            .background(Capsule().fill(Theme.fill))
            .frame(minHeight: Theme.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(Text("Mes: \(SpanishDates.monthYear(content.month))"))
        .accessibilityHint(Text("Vuelve al mes actual"))
    }

    private func budgetLine(_ budget: BudgetProgress) -> some View {
        let isOver = budget.isOver
        let magnitude = isOver ? budget.overBy : budget.remaining
        return HStack(spacing: 5) {
            Text(verbatim: MoneyFormatter.spacedString(magnitude))
                .foregroundStyle(isOver ? Theme.negativeText : Theme.ink)
            (isOver ? Text("sobre presupuesto") : Text("por gastar"))
                .foregroundStyle(Theme.inkSecondary)
        }
        .font(Theme.caption)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isOver
                ? Text("\(MoneyFormatter.spokenString(magnitude)) sobre el presupuesto")
                : Text("\(MoneyFormatter.spokenString(magnitude)) por gastar del presupuesto")
        )
    }
}

/// White pill with the month's expenses and income; it chooses which bars are shown.
struct HomeKindSwitch: View {
    let spent: Money
    let income: Money
    @Binding var selection: TransactionKind

    @Namespace private var namespace
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        HStack(spacing: 0) {
            segment(.expense, amount: spent, name: "Gastos")
            segment(.income, amount: income, name: "Ingresos")
        }
        .padding(4)
        .background(FloatingSurface(Capsule()))
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
    }

    private func segment(_ kind: TransactionKind, amount: Money, name: LocalizedStringResource) -> some View {
        let isSelected = selection == kind
        return Button { selection = kind } label: {
            HStack(spacing: 7) {
                SignBadge(isPositive: kind == .income)
                Text(verbatim: MoneyFormatter.numberString(amount))
                    .font(Theme.bodyBold)
                    .foregroundStyle(isSelected ? Theme.ink : Theme.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
            .padding(.horizontal, 19)
            .frame(minHeight: 37)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Theme.fill)
                        .strokeBorder(contrast == .increased || differentiateWithoutColor ? Theme.ink : .clear, lineWidth: 1.5)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                }
            }
            // The visible segment is 37 tall; the touch area covers the whole pill.
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: String(localized: name) + ", " + MoneyFormatter.spokenString(amount)))
        .accessibilityInputLabels([Text(name)])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
