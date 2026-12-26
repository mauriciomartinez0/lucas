import PulsoCore
import SwiftUI

/// Black banner that grows out of the top of the screen and fades at its bottom (docs/design/SPEC.md
/// §3.6): a saved movement as a row, or a short message with an optional action.
struct ToastHost: ViewModifier {
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @AccessibilityFocusState private var isActionFocused: Bool
    /// Height of the status bar; 0 inside a sheet.
    @State private var topInset: CGFloat = 0

    /// Distance from the top of the screen, like the Dynamic Island.
    private static let screenGap: CGFloat = 10
    private static let fade: CGFloat = 38

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { topInset = $0 }
            .overlay(alignment: .top) {
                if let item = toasts.current {
                    banner(item)
                        .padding(.horizontal, 12)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                        .id(item.id)
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.2), value: toasts.current)
            // It covers the clock. Not on iPhones with a Home button, where hiding the bar moves the content.
            .statusBarHidden(toasts.current != nil && topInset > 40)
    }

    private func banner(_ item: ToastCenter.Item) -> some View {
        row(item)
            .padding(.horizontal, 22)
            .padding(.top, topInset > 0 ? 2 : 16)
            .padding(.bottom, Self.fade)
            .background {
                bannerBackground.padding(.top, topInset > 0 ? Self.screenGap - topInset : 0)
            }
            // The banner is dark in both appearances.
            .environment(\.colorScheme, .dark)
            .onTapGesture { toasts.dismiss() }
            .accessibilityAction(.escape) { toasts.dismiss() }
            .gesture(DragGesture(minimumDistance: 8).onEnded { if $0.translation.height < 0 { toasts.dismiss() } })
    }

    private var bannerBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 48, style: .continuous)
        // The text stays over the solid part.
        return VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
        }
        .background(.ultraThinMaterial)
        .clipShape(shape)
        // On the dark background the banner needs an edge.
        .overlay { shape.strokeBorder(colorScheme == .dark ? Theme.outline : .clear, lineWidth: 1) }
        .shadow(color: .black.opacity(0.18), radius: 20, y: 10)
    }

    @ViewBuilder
    private func row(_ item: ToastCenter.Item) -> some View {
        if let saved = item.saved {
            MovementRow(
                category: saved.category,
                title: saved.transaction.merchant,
                tags: saved.transaction.tags,
                amount: saved.transaction.amount,
                kind: saved.transaction.kind
            )
        } else {
            HStack(spacing: 12) {
                Text(verbatim: item.message)
                    .font(Theme.bodyBold)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: Theme.control, alignment: .leading)
                if let title = item.actionTitle { actionButton(title) }
            }
        }
    }

    private func actionButton(_ title: String) -> some View {
        Button { toasts.performAction() } label: {
            Text(verbatim: title)
                .font(Theme.bodyBold)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(Capsule().fill(Theme.fill))
                .frame(minHeight: Theme.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityFocused($isActionFocused)
        .task {
            // After the sheet that caused the banner has closed.
            try? await Task.sleep(for: .milliseconds(800))
            isActionFocused = true
        }
    }
}

extension View {
    func toastHost() -> some View { modifier(ToastHost()) }
}

/// "No se pudo guardar", over whatever is on top: an alert can't appear from under a sheet.
private struct SaveFailureAlert: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { if !app.saveAlertHosts.contains(id) { app.saveAlertHosts.append(id) } }
            .onDisappear { app.saveAlertHosts.removeAll { $0 == id } }
            .alert("No se pudo guardar", isPresented: Binding(
                get: { app.saveFailed && app.saveAlertHosts.last == id },
                set: { if !$0 { app.saveFailed = false } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Intenta de nuevo. Si el problema sigue, reinicia la app.")
            }
    }
}

extension View {
    /// For the root and every sheet that saves with `StoreActions`.
    func saveFailureAlert() -> some View { modifier(SaveFailureAlert()) }
}

/// Shown when the store can't be opened.
struct LoadErrorView: View {
    let retry: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private var content: some View {
        VStack(spacing: 4) {
            EmptyState(
                emoji: "🔌",
                title: "No pudimos abrir tus datos",
                message: "Tus movimientos no se han borrado. Intenta de nuevo o reinicia el iPhone."
            )
            Button(action: retry) {
                Text("Reintentar")
                    .font(Theme.bodyBold)
                    .foregroundStyle(Theme.background)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 50)
                    .background(Capsule().fill(Theme.primaryButton))
            }
            .buttonStyle(PressScaleStyle())
        }
    }
}
