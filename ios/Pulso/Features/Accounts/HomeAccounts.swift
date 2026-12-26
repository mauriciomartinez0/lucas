import PulsoCore
import SwiftUI

/// White pills under the total with the balance of each account.
struct HomeAccounts: View {
    let balances: [AccountBalance]
    let open: (AccountID) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            pills
            ScrollView(.horizontal, showsIndicators: false) { pills }
                .scrollClipDisabled()
        }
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
