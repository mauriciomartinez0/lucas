import PulsoCore
import SwiftUI

/// White pills under the total with the balance of each account, and what they add up to.
struct HomeAccounts: View {
    let balances: [AccountBalance]
    let open: (AccountID) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // With a single account its pill already says it.
            if balances.count > 1 { total(AccountLedger.total(balances)) }
            ViewThatFits(in: .horizontal) {
                pills
                ScrollView(.horizontal, showsIndicators: false) { pills }
                    .scrollClipDisabled()
            }
        }
    }

    private func total(_ amount: Money) -> some View {
        let number = Text(verbatim: MoneyFormatter.spacedString(amount))
            .font(Theme.captionBold)
            .foregroundStyle(amount.isNegative ? Theme.negativeText : Theme.ink)
        return Text("Tienes \(number) en tus cuentas")
            .font(Theme.caption)
            .foregroundStyle(Theme.inkSecondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.margin)
            .accessibilityLabel(Text("Tienes \(MoneyFormatter.spokenString(amount)) en tus cuentas"))
    }

    private var pills: some View {
        HStack(spacing: 8) {
            ForEach(balances) { item in
                Button { open(item.id) } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: item.account.emoji).font(.system(size: 14))
                        Text(verbatim: item.account.name)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.inkSecondary)
                        Text(verbatim: MoneyFormatter.spacedString(item.balance))
                            .font(Theme.captionBold)
                            .foregroundStyle(item.balance.isNegative ? Theme.negativeText : Theme.ink)
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(FloatingSurface(Capsule()))
                    .frame(minHeight: Theme.control)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(Text(verbatim: item.account.name + ", " + MoneyFormatter.spokenString(item.balance)))
                .accessibilityInputLabels([Text(verbatim: item.account.name)])
                .accessibilityHint(Text("Abre la cuenta"))
            }
        }
        .padding(.horizontal, Theme.margin)
    }
}
