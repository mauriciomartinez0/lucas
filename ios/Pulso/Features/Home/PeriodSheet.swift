import PulsoCore
import SwiftData
import SwiftUI

/// Chooses the month of the home screen (docs/design/SPEC.md §3.4).
struct PeriodSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query(filter: RecordQueries.activeTransactions) private var records: [TransactionRecord]
    @Query private var listRecords: [ListRecord]

    /// `nil` until the user moves: the year of the month on screen.
    @State private var chosenYear: Int?

    var body: some View {
        let current = Month(containing: .now)
        let spending = spendingByMonth()
        let year = chosenYear ?? app.month.year
        let firstYear = min(spending.keys.min()?.year ?? current.year, current.year - 1, app.month.year)

        VStack(spacing: 0) {
            SheetHeader(title: "Periodo") { dismiss() }
            ScrollView {
                VStack(spacing: 14) {
                    yearPicker(year, range: firstYear...max(current.year, app.month.year))
                    grid(year, current: current, spending: spending)
                }
                .padding(.horizontal, Theme.contentMargin)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [Theme.fullSheet] : [.height(480), Theme.fullSheet])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(36)
        .presentationBackground(Theme.surface)
    }

    // MARK: Year

    private func yearPicker(_ year: Int, range: ClosedRange<Int>) -> some View {
        HStack {
            arrow("chevron.left", label: "Año anterior", isEnabled: year > range.lowerBound) { show(year - 1) }
            Spacer()
            Text(verbatim: String(year))
                .font(Theme.font(20, .bold, relativeTo: .title3))
                .foregroundStyle(Theme.ink)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(year)))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            arrow("chevron.right", label: "Año siguiente", isEnabled: year < range.upperBound) { show(year + 1) }
        }
        .padding(.top, 6)
    }

    private func arrow(
        _ systemImage: String,
        label: LocalizedStringKey,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        OutlinedCircleButton(systemImage: systemImage, label: label, action: action)
            .opacity(isEnabled ? 1 : 0.3)
            .disabled(!isEnabled)
    }

    private func show(_ year: Int) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.35)) { chosenYear = year }
        Announcer.post(String(year))
    }

    // MARK: Months

    private func grid(_ year: Int, current: Month, spending: [Month: Money]) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 10),
            count: dynamicTypeSize >= .accessibility4 ? 1 : dynamicTypeSize.isAccessibilitySize ? 2 : 3
        )
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach((1...12).compactMap { Month(year: year, month: $0) }, id: \.self) { month in
                cell(month, current: current, spent: spending[month] ?? .zero())
            }
        }
    }

    private func cell(_ month: Month, current: Month, spent: Money) -> some View {
        let isSelected = month == app.month
        let isFuture = month > current
        let name = SpanishDates.monthName(month.month).capitalized
        return Button {
            app.month = month
            app.play(.selection)
            dismiss()
        } label: {
            VStack(spacing: 1) {
                Text(verbatim: name)
                    .font(Theme.bodyBold)
                    .foregroundStyle(isSelected ? Theme.background : Theme.ink)
                Text(verbatim: spent.isZero ? "–" : MoneyFormatter.barString(spent))
                    .font(Theme.caption)
                    .foregroundStyle(isSelected ? Theme.background.opacity(0.75) : Theme.inkSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isSelected ? Theme.primaryButton : Theme.fill)
            )
        }
        .buttonStyle(PressScaleStyle())
        .disabled(isFuture)
        .opacity(isFuture ? 0.4 : 1)
        .accessibilityLabel(Text(verbatim: SpanishDates.monthYear(month)))
        .accessibilityValue(
            isFuture ? Text(verbatim: "") : Text("\(MoneyFormatter.spokenString(spent)) gastados")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Expenses of the list on screen, in one pass.
    private func spendingByMonth() -> [Month: Money] {
        let listID = listRecords.contains { $0.id == app.listID.rawValue } ? app.listID : .personal
        let expense = TransactionKind.expense.rawValue
        var result: [Month: Money] = [:]
        for record in records where record.kindRaw == expense && StoredList.id(record.listID) == listID {
            let amount = Money(minorUnits: record.amountMinor)
            let month = Month(containing: record.date)
            result[month] = (result[month] ?? .zero()).saturatingAdding(amount)
        }
        return result
    }
}
