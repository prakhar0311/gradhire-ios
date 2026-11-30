import SwiftUI

// MARK: - Job Search Field

/// Search field for the All Jobs tab.
struct JobSearchField: View {

    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    let onSubmit: () -> Void

    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 15

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: fontSize - 1, weight: .semibold))
                .foregroundColor(isFocused.wrappedValue ? AppTheme.textPrimary : AppTheme.textSecondary)
                .accessibilityHidden(true)

            TextField(
                "",
                text: $text,
                prompt: Text("Search title, company or skill").foregroundColor(AppTheme.textTertiary)
            )
            .font(.system(size: fontSize))
            .foregroundColor(AppTheme.textPrimary)
            .tint(AppTheme.accent)
            .focused(isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit(onSubmit)
            .accessibilityLabel("Search jobs")

            if !text.isEmpty {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: fontSize))
                        .foregroundColor(AppTheme.textTertiary)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    isFocused.wrappedValue ? AppTheme.accent : AppTheme.border,
                    lineWidth: isFocused.wrappedValue ? 1.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture { isFocused.wrappedValue = true }
        .animation(.easeOut(duration: 0.15), value: isFocused.wrappedValue)
    }
}

// MARK: - Suggestions

/// Shown while the search field is focused and empty.
struct JobSearchSuggestions: View {

    let recentSearches: [String]
    let onSelect: (String) -> Void
    let onRemoveRecent: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {

            if !recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    sectionTitle("RECENT")

                    ForEach(recentSearches, id: \.self) { term in
                        HStack(spacing: 10) {
                            Button {
                                onSelect(term)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.subheadline)
                                        .foregroundColor(AppTheme.textTertiary)
                                        .accessibilityHidden(true)
                                    Text(term)
                                        .font(.body)
                                        .foregroundColor(AppTheme.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 40)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Search \(term)")

                            Button {
                                onRemoveRecent(term)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(AppTheme.textTertiary)
                                    .frame(width: 40, height: 40)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(term) from recent searches")
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("TRY")
                SearchChips(terms: JobSearchViewModel.suggestions, onSelect: onSelect)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .sectionLabelStyle()
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Chips

struct SearchChips: View {

    let terms: [String]
    let onSelect: (String) -> Void

    var body: some View {
        ChipFlowLayout(spacing: 8) {
            ForEach(terms, id: \.self) { term in
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onSelect(term)
                } label: {
                    Text(term)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(AppTheme.textPrimary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                        .background(AppTheme.surface, in: Capsule())
                        .overlay(Capsule().stroke(AppTheme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Flow Layout

/// Wraps chips onto as many lines as they need.
struct ChipFlowLayout: Layout {

    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = Self.size(of: subviews[index], maxWidth: bounds.width)
                subviews[index].place(
                    at: CGPoint(x: x, y: bounds.minY + row.y),
                    proposal: ProposedViewSize(width: size.width, height: size.height)
                )
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()

        for index in subviews.indices {
            let size = Self.size(of: subviews[index], maxWidth: maxWidth)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width

            if needed > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row(y: current.y + current.height + spacing)
            }

            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }

        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }

    /// Its natural size, or wrapped to the row's width when wider (large text)
    private static func size(of subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let natural = subview.sizeThatFits(.unspecified)
        guard natural.width > maxWidth, maxWidth.isFinite else { return natural }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }
}
