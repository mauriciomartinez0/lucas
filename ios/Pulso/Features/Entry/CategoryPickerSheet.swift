import PulsoCore
import SwiftData
import SwiftUI

/// Grid of categories: a large emoji on its tint and the name.
struct CategoryPickerSheet: View {
    let selection: CategoryID
    let onPick: (CategoryID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \CategoryRecord.sortOrder) private var records: [CategoryRecord]

    var body: some View {
        let categories = CategoryOrdering.sorted(records.map(\.value).filter { !$0.isHidden || $0.id == selection })
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
            count: dynamicTypeSize.isAccessibilitySize ? 2 : 3
        )
        VStack(spacing: 0) {
            SheetHeader(title: "Categoría") { dismiss() }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(categories) { category in
                        Button {
                            onPick(category.id)
                            dismiss()
                        } label: {
                            VStack(spacing: 8) {
                                EmojiCircle(category, size: 76)
                                    .padding(4)
                                    .overlay {
                                        if category.id == selection {
                                            Circle().strokeBorder(Theme.ink, lineWidth: 2)
                                        }
                                    }
                                Text(verbatim: category.name)
                                    .font(Theme.font(13.5, category.id == selection ? .bold : .semibold, relativeTo: .footnote))
                                    .foregroundStyle(Theme.ink)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScaleStyle())
                        .accessibilityLabel(Text(verbatim: category.name))
                        .accessibilityAddTraits(category.id == selection ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Theme.contentMargin)
                .padding(.vertical, 20)
            }
        }
        .presentationDetents([.fraction(0.7), .large])
        .presentationCornerRadius(36)
        .presentationBackground(Theme.surface)
    }
}
