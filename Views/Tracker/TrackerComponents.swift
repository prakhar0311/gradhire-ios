import SwiftUI

// MARK: - Status Colors

extension ApplicationStatus {

    var color: Color {
        switch self {
        case .saved:        return AppTheme.accent
        case .applied:      return AppTheme.teal
        case .interviewing: return AppTheme.blue
        case .offer:        return AppTheme.warning
        case .rejected:     return AppTheme.danger
        }
    }

    /// Behind white text (swipe actions)
    var solidColor: Color {
        switch self {
        case .saved:        return AppTheme.solidAccent
        case .applied:      return AppTheme.solidTeal
        case .interviewing: return AppTheme.solidBlue
        case .offer:        return AppTheme.solidWarning
        case .rejected:     return AppTheme.solidDanger
        }
    }

    /// Badge background; `color` text on it meets AA in both themes
    var softColor: Color {
        switch self {
        case .saved:        return AppTheme.accentSoft
        case .applied:      return AppTheme.tealSoft
        case .interviewing: return AppTheme.blueSoft
        case .offer:        return AppTheme.warningSoft
        case .rejected:     return AppTheme.dangerSoft
        }
    }
}

// MARK: - Status Badge

/// "Saved" / "Applied" / … pill shown on job cards and in the tracker.
struct StatusBadge: View {

    let status: ApplicationStatus
    var showsIcon = true

    var body: some View {
        HStack(spacing: 4) {
            if showsIcon {
                Image(systemName: status.icon)
                    .font(.caption2.weight(.bold))
                    .imageScale(.small)
            }
            Text(status.title)
                .font(.caption.weight(.semibold))
        }
        .foregroundColor(status.color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(status.softColor, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Status: \(status.title)")
    }
}

// MARK: - Bookmark Confirmation

extension View {

    /// Tapping a filled bookmark: Applied or later only clears the bookmark;
    /// a Saved job with notes is removed (with its notes) after asking.
    func bookmarkConfirmationDialog(_ confirmation: Binding<TrackerStore.BookmarkConfirmation?>) -> some View {
        modifier(BookmarkConfirmationDialog(confirmation: confirmation))
    }
}

private struct BookmarkConfirmationDialog: ViewModifier {

    @Binding var confirmation: TrackerStore.BookmarkConfirmation?
    @EnvironmentObject private var tracker: TrackerStore

    private var title: String {
        if case .removeWithNotes = confirmation { return "Remove from tracker?" }
        return "Remove from saved jobs?"
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(
            title,
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible,
            presenting: confirmation
        ) { confirmation in
            switch confirmation {
            case .removeWithNotes(let job):
                Button("Remove", role: .destructive) {
                    tracker.remove(job.id)
                    Telemetry.log(.jobUnsaved)
                }
            case .unbookmark(let job, _):
                Button("Remove from saved", role: .destructive) { tracker.setBookmarked(false, for: job.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { confirmation in
            switch confirmation {
            case .removeWithNotes(let job):
                Text("\(job.title) at \(job.company) and your notes will be removed from your tracker.")
            case .unbookmark(_, let status):
                Text("Your application status (\(status.title)) stays in your tracker.")
            }
        }
    }
}

// MARK: - Remove Confirmation

extension View {

    /// Asks before removing a job that's past Saved (its history is deleted).
    func removeTrackedJobDialog(job: Binding<Job?>) -> some View {
        modifier(RemoveTrackedJobDialog(job: job))
    }
}

private struct RemoveTrackedJobDialog: ViewModifier {

    @Binding var job: Job?
    @EnvironmentObject private var tracker: TrackerStore

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Remove from tracker?",
            isPresented: Binding(get: { job != nil }, set: { if !$0 { job = nil } }),
            titleVisibility: .visible,
            presenting: job
        ) { job in
            Button("Remove", role: .destructive) {
                tracker.remove(job.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { job in
            Text("\(job.title) at \(job.company) and its status history will be removed from your tracker.")
        }
    }
}

// MARK: - Bookmark Toolbar Button (job detail)

struct TrackJobButton: View {

    let job: Job

    @EnvironmentObject private var tracker: TrackerStore
    @State private var confirmation: TrackerStore.BookmarkConfirmation?

    var body: some View {
        let isBookmarked = tracker.isBookmarked(job.id)

        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            confirmation = tracker.bookmarkTapped(job)
        } label: {
            Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                .font(.body.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundColor(isBookmarked ? AppTheme.accent : AppTheme.textSecondary)
        }
        .accessibilityLabel(isBookmarked ? "Remove from saved jobs" : "Save job")
        .bookmarkConfirmationDialog($confirmation)
    }
}
