import SwiftUI

// MARK: - Tracker View

struct TrackerView: View {

    @EnvironmentObject private var tracker: TrackerStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var session: AppSession
    @StateObject private var network = NetworkMonitor.shared

    @State private var confirmRemove: Job?
    @State private var statusChoice: TrackedApplication?

    private var visibleItems: [TrackedApplication] {
        tracker.items(matching: router.trackerFilter)
    }

    /// All · Saved · Applied … Rejected. "Saved" is every bookmarked job,
    /// whatever its status (a job still at status Saved is always bookmarked).
    private var chipFilters: [TrackerFilter] {
        [.bookmarked] + ApplicationStatus.allCases.filter { $0 != .saved }.map { .status($0) }
    }

    var body: some View {
        ZStack {
            AppBackground()

            if !tracker.isSignedIn {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        header
                        guestCard
                    }
                    .padding(.top, 16)
                }
            } else {
                list
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                AccountButton()
            }
        }
        .removeTrackedJobDialog(job: $confirmRemove)
        .confirmationDialog(
            "Change status",
            isPresented: Binding(get: { statusChoice != nil }, set: { if !$0 { statusChoice = nil } }),
            titleVisibility: .visible,
            presenting: statusChoice
        ) { item in
            ForEach(ApplicationStatus.allCases, id: \.self) { status in
                Button(status == item.status ? "\(status.title) (current)" : status.title) {
                    changeStatus(item, to: status)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: List

    private var list: some View {
        List {
            Group {
                header
                filterChips
                    .padding(.bottom, 12)

                if let banner = syncBanner {
                    banner
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }

                if tracker.items.isEmpty && !tracker.hasSynced && tracker.isSyncing {
                    ForEach(0..<4, id: \.self) { _ in
                        DarkSkeletonCard()
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }
                } else if tracker.items.isEmpty {
                    emptyState
                } else if visibleItems.isEmpty {
                    filteredEmptyState
                } else {
                    ForEach(visibleItems) { item in
                        row(item)
                    }
                }

                Spacer(minLength: 40)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .refreshable { await tracker.sync() }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: visibleItems)
    }

    private func row(_ item: TrackedApplication) -> some View {
        TrackerRow(item: item)
            .background(
                NavigationLink("", destination: TrackerDetailView(jobId: item.jobId))
                    .opacity(0)
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if let next = item.status.next {
                    Button {
                        changeStatus(item, to: next)
                    } label: {
                        Label(next.title, systemImage: next.icon)
                    }
                    .tint(next.solidColor)
                }
                Button {
                    statusChoice = item
                } label: {
                    Label("Status", systemImage: "ellipsis.circle")
                }
                .tint(AppTheme.solidAccent)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: item.status == .saved) {
                Button(role: item.status == .saved ? .destructive : nil) {
                    remove(item)
                } label: {
                    Label("Remove", systemImage: "trash")
                }
                .tint(AppTheme.solidDanger)
            }
            .contextMenu {
                ForEach(ApplicationStatus.allCases, id: \.self) { status in
                    Button {
                        changeStatus(item, to: status)
                    } label: {
                        Label(status.title, systemImage: status.icon)
                    }
                    .disabled(status == item.status)
                }
                Divider()
                Button(role: .destructive) {
                    remove(item)
                } label: {
                    Label("Remove", systemImage: "trash")
                }
            }
    }

    private func changeStatus(_ item: TrackedApplication, to status: ApplicationStatus) {
        guard status != item.status else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        tracker.setStatus(status, for: item.jobId)
    }

    private func remove(_ item: TrackedApplication) {
        if item.status == .saved {
            tracker.remove(item.jobId)
        } else {
            confirmRemove = item.job
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Applications")
                .font(.largeTitle.bold())
                .foregroundColor(AppTheme.textPrimary)

            Text(
                tracker.isSignedIn
                ? "Every job you've saved or applied to, in one place"
                : "Keep track of every job you apply to"
            )
            .font(.subheadline)
            .foregroundColor(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "All", count: tracker.items.count, filter: nil)
                ForEach(chipFilters, id: \.self) { filter in
                    chip(title: filter.title, count: tracker.items(matching: filter).count, filter: filter)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(title: String, count: Int, filter: TrackerFilter?) -> some View {
        let isSelected = router.trackerFilter == filter
        let tint: Color = switch filter {
        case .status(let status): status.color
        case .bookmarked, nil: AppTheme.accent
        }
        let softTint: Color = switch filter {
        case .status(let status): status.softColor
        case .bookmarked, nil: AppTheme.accentSoft
        }

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                router.trackerFilter = filter
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundColor(isSelected ? tint : AppTheme.textSecondary)
            .background(isSelected ? softTint : AppTheme.surface, in: Capsule())
            .overlay(Capsule().stroke(isSelected ? .clear : AppTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Banners and Empty States

    private var syncBanner: DarkInlineBanner? {
        if !network.isConnected {
            guard tracker.pendingCount > 0 else { return nil }
            let count = tracker.pendingCount
            return DarkInlineBanner(
                message: "You're offline. \(count) change\(count == 1 ? "" : "s") will sync when you're back online."
            )
        }
        if let error = tracker.syncError {
            return DarkInlineBanner(
                message: error,
                actionTitle: "Retry",
                action: { Task { await tracker.sync() } },
                isBusy: tracker.isSyncing,
                busyTitle: "Syncing…"
            )
        }
        return nil
    }

    private var emptyState: some View {
        DarkEmptyView(
            icon: "bookmark",
            title: "No applications yet",
            message: "Tap the bookmark on any job to save it here, then track it from Saved to Offer.",
            actionTitle: "Browse jobs",
            action: { router.show(.jobs) }
        )
        .padding(.horizontal, 16)
    }

    private var filteredEmptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: router.trackerFilter?.icon ?? "tray")
                .font(.title2)
                .foregroundColor(AppTheme.textTertiary)
                .accessibilityHidden(true)
            Text("Nothing in \(router.trackerFilter?.title ?? "this list") yet")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppTheme.textSecondary)
            Button("Show all") {
                withAnimation { router.trackerFilter = nil }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(AppTheme.accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var guestCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "checklist")
                .font(.title2.weight(.semibold))
                .foregroundColor(AppTheme.accent)
                .frame(width: 60, height: 60)
                .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)

            Text("Sign in to track your applications")
                .font(.title3.bold())
                .foregroundColor(AppTheme.textPrimary)
                .multilineTextAlignment(.center)

            Text("Save jobs, mark them as applied, and follow each one through to an offer, on any device.")
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button("Sign In") {
                session.requireAccount(.tracker)
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 4)

            Button("Browse jobs") { router.show(.jobs) }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppTheme.accent)
                .frame(minHeight: 44)
        }
        .card(padding: 22, cornerRadius: 18)
        .padding(.horizontal, 16)
    }
}

// MARK: - Tracker Row

struct TrackerRow: View {

    let item: TrackedApplication
    @Environment(\.dynamicTypeSize) private var typeSize

    private var dateText: String {
        if item.status.hasApplied, let appliedAt = item.appliedAt {
            return "Applied \(Self.relative(appliedAt))"
        }
        return "Updated \(Self.relative(item.updatedAt))"
    }

    static func relative(_ date: Date) -> String {
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: date),
            to: Calendar.current.startOfDay(for: Date())
        ).day ?? 0

        switch days {
        case ..<1: return "today"
        case 1:    return "yesterday"
        case 2..<7: return "\(days) days ago"
        default:   return date.formatted(.dateTime.day().month(.abbreviated))
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: "building.2.fill")
                    .font(.title3)
                    .foregroundColor(item.status.color)
                    .frame(width: 48, height: 48)
                    .background(item.status.softColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(item.snapshot.title)
                    .font(.headline)
                    .foregroundColor(AppTheme.textPrimary)
                    .lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                    .fixedSize(horizontal: false, vertical: true)

                Text(item.snapshot.company)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                    .lineLimit(2)

                ChipFlowLayout(spacing: 8) {
                    StatusBadge(status: item.status)
                    HStack(spacing: 6) {
                        Text(dateText)
                            .font(.caption)
                            .foregroundColor(AppTheme.textSecondary)
                        if item.isPendingSync {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(AppTheme.textTertiary)
                                .accessibilityLabel("Waiting to sync")
                        }
                    }
                    .padding(.vertical, 4)
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundColor(AppTheme.textTertiary)
                .padding(.top, 4)
                .accessibilityHidden(true)
        }
        .card(padding: 16, cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
