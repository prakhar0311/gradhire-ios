import SwiftUI

// MARK: - Jobs Filter Bar

/// Result count plus an optional sort menu, shared by the "For You" and
/// "All Jobs" tabs.
struct JobsFilterBar: View {

    var sort: Binding<JobSort>? = nil  // nil hides the sort menu (All Jobs has no scores)
    let resultCount: Int?

    var body: some View {
        HStack(spacing: 8) {

            if let resultCount {
                Text("\(resultCount) \(resultCount == 1 ? "job" : "jobs")")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppTheme.textSecondary)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: resultCount)
            }

            Spacer(minLength: 4)

            if let sort {
                Menu {
                    Picker("Sort", selection: sort) {
                        ForEach(JobSort.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                } label: {
                    FilterChip(
                        icon: "arrow.up.arrow.down",
                        title: sort.wrappedValue.title,
                        isActive: sort.wrappedValue != .bestMatch
                    )
                }
                .accessibilityLabel("Sort: \(sort.wrappedValue.title)")
            }
        }
        .frame(minHeight: 30)
    }
}

// MARK: - Filter Chip

private struct FilterChip: View {

    let icon: String
    let title: String
    let isActive: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
            Text(title)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.bold))
        }
        .foregroundColor(isActive ? AppTheme.accent : AppTheme.textSecondary)
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(isActive ? AppTheme.accentSoft : AppTheme.surface, in: Capsule())
        .overlay(Capsule().stroke(isActive ? .clear : AppTheme.border, lineWidth: 0.5))
        // Badge dot marks a non-default choice
        .overlay(alignment: .topTrailing) {
            if isActive {
                Circle()
                    .fill(AppTheme.accent)
                    .frame(width: 7, height: 7)
                    .overlay(Circle().stroke(AppTheme.background, lineWidth: 1.5))
                    .offset(x: 1, y: -1)
            }
        }
    }
}
