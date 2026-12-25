import PulsoCore
import SwiftUI

/// "+" and search on the left, the microphone on the right. Searching turns the left pill into a field.
struct HomeBottomBar: View {
    @Binding var search: HomeSearch
    let suggestions: [String]
    /// `nil` with Reduce Motion.
    let animation: Animation?
    let onAdd: () -> Void
    let onVoice: () -> Void

    @Namespace private var namespace
    @FocusState private var isFieldFocused: Bool
    @AccessibilityFocusState private var isSearchButtonFocused: Bool
    @State private var tagsWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var fieldHeight: CGFloat = 48

    var body: some View {
        Group {
            if search.isActive {
                searchBar
            } else {
                actions
            }
        }
        .frame(maxWidth: .infinity)
        .background { HomeFade(edge: .bottom) }
    }

    // MARK: Actions

    private var actions: some View {
        HStack(alignment: .bottom) {
            HStack(spacing: 0) {
                iconButton("plus", size: 19, label: "Agregar movimiento", action: onAdd)
                iconButton("magnifyingglass", size: 19, label: "Buscar") {
                    withAnimation(animation) { search.isActive = true }
                }
                .accessibilityFocused($isSearchButtonFocused)
            }
            .padding(.horizontal, 3)
            .background(pillBackground)
            Spacer()
            Button(action: onVoice) {
                Image(systemName: "mic")
                    .font(.system(size: 25))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(
                        Circle().fill(Theme.coral)
                            .shadow(color: Theme.coral.opacity(0.3), radius: 12, y: 5)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(Text("Dictar un movimiento"))
            .accessibilityAddTraits(.startsMediaSession)
            .accessibilityShowsLargeContentViewer { Label("Dictar un movimiento", systemImage: "mic") }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 14)
    }

    private func iconButton(
        _ systemImage: String,
        size: CGFloat,
        label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: Theme.control, height: Theme.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(Text(label))
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: systemImage) }
    }

    private var pillBackground: some View {
        FloatingSurface(Capsule())
            .matchedGeometryEffect(id: "pill", in: namespace)
    }

    // MARK: Search

    private var searchBar: some View {
        VStack(spacing: 10) {
            if !suggestions.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { tag in
                            Button { add(tag) } label: { suggestion(tag) }
                                .buttonStyle(PressScaleStyle())
                                .accessibilityLabel(Text("Filtrar por \(Tags.display(tag))"))
                        }
                    }
                    .padding(.horizontal, Theme.margin)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
            HStack(spacing: 8) {
                field
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 48, height: 48)
                        .background(FloatingSurface(Circle()))
                        .contentShape(Circle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(Text("Cerrar la búsqueda"))
            }
            .padding(.horizontal, Theme.margin)
        }
        .padding(.bottom, 10)
    }

    private func suggestion(_ tag: String) -> some View {
        Text(verbatim: Tags.display(tag))
            .font(Theme.font(14))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(FloatingSurface(Capsule()))
            .frame(minHeight: Theme.control)
            .contentShape(Rectangle())
    }

    private var field: some View {
        HStack(spacing: 8) {
            if !search.tags.isEmpty { chosenTags }
            TextField(text: $search.text, prompt: Text("Buscar").foregroundStyle(Theme.inkSecondary)) {
                Text("Buscar")
            }
            .font(Theme.body)
            .foregroundStyle(Theme.ink)
            .tint(Theme.ink)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .focused($isFieldFocused)
            .onSubmit(submit)
            .frame(minWidth: 70)
        }
        .padding(.leading, search.tags.isEmpty ? 18 : 6)
        .padding(.trailing, 16)
        .frame(minHeight: fieldHeight)
        .background(pillBackground)
        .contentShape(Capsule())
        .onTapGesture { isFieldFocused = true }
        .onAppear { isFieldFocused = true }
    }

    /// As wide as the tags, up to a point; then they scroll.
    private var chosenTags: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(search.tags, id: \.self) { tag in
                    Button {
                        withAnimation(animation) { search.tags.removeAll { $0 == tag } }
                    } label: {
                        Text(verbatim: Tags.display(tag))
                            .font(Theme.font(15))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .padding(.horizontal, 11)
                            .frame(minHeight: 36)
                            .background(Capsule().fill(Theme.fill))
                            .frame(minHeight: Theme.control)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityLabel(Text("Quitar \(Tags.display(tag))"))
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tagsWidth = $0 }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(width: min(max(tagsWidth, 1), 180))
        .clipShape(Capsule())
    }

    /// Adds the tag; the text that was used to find it is no longer needed.
    private func add(_ tag: String) {
        withAnimation(animation) {
            search.tags = Tags.normalized(search.tags + [tag])
            search.text = ""
        }
    }

    /// "#cine" + return turns into a tag when it exists.
    private func submit() {
        guard search.text.hasPrefix("#"), let tag = Tags.normalize(search.text), suggestions.contains(tag) else { return }
        add(tag)
    }

    private func close() {
        isFieldFocused = false
        withAnimation(animation) { search = HomeSearch() }
        // The button that had VoiceOver's focus is gone.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            isSearchButtonFocused = true
        }
    }
}
