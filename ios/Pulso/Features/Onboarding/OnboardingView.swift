import PulsoCore
import SwiftUI

/// Three-page introduction (docs/design/SPEC.md §3.5). Shown once, and again from Ajustes.
struct OnboardingView: View {
    let onFinish: () -> Void

    private struct Page {
        let emoji: String
        let tint: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
    }

    private let pages: [Page] = [
        Page(
            emoji: "🍔",
            tint: DefaultCategories.Palette.restaurants,
            title: "Anota un gasto en segundos",
            text: "Escríbelo o díctalo. La categoría se elige sola y la cambias cuando quieras."
        ),
        Page(
            emoji: "🛍️",
            tint: DefaultCategories.Palette.shopping,
            title: "Tu mes en una pantalla",
            text: "Mira cuánto llevas y en qué se te va, sin menús ni tablas."
        ),
        Page(
            emoji: "🔒",
            tint: DefaultCategories.Palette.education,
            title: "Tus datos se quedan contigo",
            text: "Todo se guarda en tu iPhone, sin crear una cuenta. Tu voz tampoco sale de él."
        ),
    ]

    @State private var index = 0
    /// Moves VoiceOver to the title of the page that "Siguiente" opened.
    @AccessibilityFocusState private var focusedPage: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLast: Bool { index == pages.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button(action: onFinish) {
                    Text("Omitir")
                        .font(Theme.bodyBold)
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: Theme.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .opacity(isLast ? 0 : 1)
                .disabled(isLast)
                .accessibilityHidden(isLast)
            }
            .padding(.horizontal, 8)

            TabView(selection: $index) {
                ForEach(pages.indices, id: \.self) { page(pages[$0], number: $0).tag($0) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            dots.padding(.bottom, 24)

            SettingsPrimaryButton(title: isLast ? "Empezar" : "Siguiente", action: next)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
        }
        .background(Theme.background.ignoresSafeArea())
        .interactiveDismissDisabled()
    }

    private func page(_ page: Page, number: Int) -> some View {
        // Scrolls only when large text doesn't fit.
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    EmojiCircle(emoji: page.emoji, tint: Theme.tint(page.tint), size: 168)
                        .padding(.bottom, 26)
                    Text(page.title)
                        .font(Theme.font(34, .extraBold, relativeTo: .largeTitle))
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focusedPage, equals: number)
                    Text(page.text)
                        .font(Theme.font(17))
                        .foregroundStyle(Theme.inkSecondary)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(pages.indices, id: \.self) { page in
                Capsule()
                    .fill(page == index ? Theme.ink : Theme.inkTertiary)
                    .frame(width: page == index ? 20 : 7, height: 7)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Página \(index + 1) de \(pages.count)"))
    }

    private func next() {
        if isLast {
            onFinish()
        } else if reduceMotion {
            index += 1
        } else {
            withAnimation { index += 1 }
        }
        focusedPage = index
    }
}
