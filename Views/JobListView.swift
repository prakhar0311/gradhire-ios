import SwiftUI
import UIKit

// MARK: - Jobs Tab

enum JobsTab: String, CaseIterable, Identifiable {
    case forYou = "For You"
    case allJobs = "All Jobs"

    var id: String { rawValue }
}

// MARK: - Job List View

struct JobListView: View {

    let country: String
    @Binding var selectedTab: JobsTab

    @EnvironmentObject private var tracker: TrackerStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var matchedJobs: MatchedJobsViewModel
    @EnvironmentObject private var allJobs: AllJobsViewModel
    @EnvironmentObject private var search: JobSearchViewModel
    @EnvironmentObject private var resumeManager: ResumeManager
    @StateObject private var backend = BackendStatus.shared

    @State private var bookmarkConfirmation: TrackerStore.BookmarkConfirmation?
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {

            AppBackground()

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {

                    header

                    JobsTabPicker(selection: $selectedTab)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)

                    switch selectedTab {
                    case .forYou:  forYouContent
                    case .allJobs: allJobsSection
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 16)
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable {
                switch selectedTab {
                case .forYou:  await matchedJobs.refresh()
                case .allJobs where search.isSearching: await search.refresh()
                case .allJobs: await allJobs.refresh()
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                AccountButton()
            }
        }
        .bookmarkConfirmationDialog($bookmarkConfirmation)
        .onAppear {
            search.setCountry(country)
            recover()
            logJobsViewed()
        }
        .onChange(of: selectedTab) { _, tab in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            searchFocused = false
            recover()
            logJobsViewed()
        }
    }

    private func logJobsViewed() {
        Telemetry.log(.jobsViewed(tab: selectedTab == .forYou ? .forYou : .allJobs))
    }

    /// Opening the tab (or switching to a list) restarts anything stuck or
    /// failed, so the tab always ends in content, empty or an error.
    private func recover() {
        switch selectedTab {
        case .allJobs:
            allJobs.loadIfNeeded(country: country)
        case .forYou:
            if resumeManager.availability == .failed {
                resumeManager.refreshAccount()
            } else {
                matchedJobs.recoverIfNeeded()
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(selectedTab == .forYou ? "Best Matches" : "New Grad Jobs")
                .font(.largeTitle.bold())
                .foregroundColor(AppTheme.textPrimary)

            Text(
                selectedTab == .forYou
                ? "AI matched roles for your resume"
                : "Fresh entry-level openings, newest first"
            )
            .font(.subheadline)
            .foregroundColor(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    // MARK: - For You

    @ViewBuilder
    private var forYouContent: some View {
        switch resumeManager.availability {
        case .loading:
            // Signed in, still finding the active resume: never "Upload" here
            skeletonList

        case .failed:
            DarkErrorView(message: "We couldn't load your saved resume. Check your connection and try again.", retryAction: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                resumeManager.refreshAccount()
            })
            .padding(.horizontal, 16)

        case .none:
            DarkEmptyView(
                icon: "doc.text.magnifyingglass",
                title: "Get matched to jobs",
                message: "Upload your resume to see roles matched to your skills.",
                actionTitle: "Upload Resume",
                action: { router.show(.resume) }
            )
            .padding(.horizontal, 16)

        case .available:
            switch matchedJobs.state {
            case .idle, .loading:
                skeletonList

            case .failed(let message):
                DarkErrorView(message: message, retryAction: {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    matchedJobs.retry()
                })
                .padding(.horizontal, 16)

            case .empty:
                DarkEmptyView(
                    title: "No matches found",
                    message: "We couldn't find entry-level roles for this resume right now. Check All Jobs or try again later.",
                    actionTitle: "Browse All Jobs",
                    action: { selectedTab = .allJobs }
                )
                .padding(.horizontal, 16)

            case .loaded:
                let visibleJobs = matchedJobs.visibleJobs

                JobsFilterBar(
                    sort: $matchedJobs.sort,
                    resultCount: visibleJobs.count
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

                jobRows(visibleJobs)
            }
        }
    }

    // MARK: - All Jobs

    private var showsSuggestions: Bool {
        searchFocused && search.text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private var allJobsSection: some View {
        JobSearchField(text: $search.text, isFocused: $searchFocused, onSubmit: search.submit)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

        if showsSuggestions {
            JobSearchSuggestions(
                recentSearches: search.recentSearches,
                onSelect: { term in
                    search.select(term)
                    searchFocused = false
                },
                onRemoveRecent: search.removeRecentSearch
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        } else if search.isSearching {
            searchContent
        } else {
            allJobsContent
        }
    }

    // MARK: - Search Results

    @ViewBuilder
    private var searchContent: some View {
        let query = search.activeQuery ?? ""

        switch search.state {
        case .idle, .loading:
            skeletonList

        case .failed(let message):
            DarkErrorView(message: message, retryAction: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                search.retry()
            })
            .padding(.horizontal, 16)

        case .empty:
            VStack(spacing: 18) {
                DarkEmptyView(
                    icon: "magnifyingglass",
                    title: "No jobs found for \u{201C}\(query)\u{201D}",
                    message: "Try a broader term, like a role or a skill."
                )
                SearchChips(
                    terms: JobSearchViewModel.suggestions.filter { $0.lowercased() != query.lowercased() },
                    onSelect: { term in
                        search.select(term)
                        searchFocused = false
                    }
                )
            }
            .padding(.horizontal, 16)

        case .loaded:
            Text(searchCountText(query))
                .font(.footnote.weight(.semibold))
                .foregroundColor(AppTheme.textSecondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .accessibilityAddTraits(.updatesFrequently)

            if let refreshError = search.refreshError {
                DarkInlineBanner(message: refreshError, onDismiss: search.dismissRefreshError)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }

            jobRows(search.jobs, onOpen: search.resultOpened)

            searchPaginationFooter
        }
    }

    private func searchCountText(_ query: String) -> String {
        let count = search.total
        let number = search.totalIsExact ? "\(count)" : "\(count)+"
        let noun = count == 1 && search.totalIsExact ? "job" : "jobs"
        return "\(number) \(noun) for \u{201C}\(query)\u{201D}"
    }

    @ViewBuilder
    private var searchPaginationFooter: some View {
        if let loadMoreError = search.loadMoreError {
            DarkInlineBanner(
                message: loadMoreError,
                actionTitle: "Retry",
                action: search.retryLoadMore
            )
            .padding(.horizontal, 16)

        } else if search.hasMore {
            ProgressView()
                .tint(AppTheme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .onAppear { search.loadMoreIfNeeded() }

        } else {
            Text("That's every match")
                .font(.footnote.weight(.medium))
                .foregroundColor(AppTheme.textTertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
    }

    // MARK: - Feed

    @ViewBuilder
    private var allJobsContent: some View {
        switch allJobs.state {
        case .idle, .loading:
            skeletonList

        case .failed(let message):
            DarkErrorView(message: message, retryAction: {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                allJobs.retry()
            })
            .padding(.horizontal, 16)

        case .empty:
            DarkEmptyView(
                title: "No new grad jobs right now",
                message: "New openings are posted daily. Pull down to refresh or check back soon."
            )
            .padding(.horizontal, 16)

        case .loaded:
            JobsFilterBar(resultCount: allJobs.total ?? allJobs.jobs.count)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

            if let refreshError = allJobs.refreshError {
                DarkInlineBanner(message: refreshError, onDismiss: allJobs.dismissRefreshError)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }

            jobRows(allJobs.jobs)

            paginationFooter
        }
    }

    @ViewBuilder
    private var paginationFooter: some View {
        if let loadMoreError = allJobs.loadMoreError {
            DarkInlineBanner(
                message: loadMoreError,
                actionTitle: "Retry",
                action: allJobs.retryLoadMore
            )
            .padding(.horizontal, 16)

        } else if allJobs.hasMore {
            ProgressView()
                .tint(AppTheme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .onAppear { allJobs.loadMoreIfNeeded() }

        } else {
            Text("You're all caught up")
                .font(.footnote.weight(.medium))
                .foregroundColor(AppTheme.textTertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
    }

    // MARK: - Shared Rows

    private func bookmarkTapped(_ job: Job) {
        bookmarkConfirmation = tracker.bookmarkTapped(job)
    }

    @ViewBuilder
    private var skeletonList: some View {
        if backend.isWaking {
            WakingNotice()
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
        ForEach(0..<5, id: \.self) { _ in
            DarkSkeletonCard()
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
    }

    private func jobRows(_ jobs: [Job], onOpen: (() -> Void)? = nil) -> some View {
        // Both tabs share one LazyVStack and a job has the same stable ID in
        // both lists, so scope row identity by tab; otherwise the lazy stack
        // can reuse a "For You" card (with its score) on the "All Jobs" tab.
        ForEach(jobs.map { TabScopedJob(tab: selectedTab, job: $0) }) { item in
            NavigationLink(destination: JobDetailView(job: item.job)) {
                DarkJobCard(
                    job: item.job,
                    status: tracker.status(for: item.job.id),
                    isBookmarked: tracker.isBookmarked(item.job.id),
                    onBookmarkTap: { bookmarkTapped(item.job) }
                )
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { onOpen?() })
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }
}

private struct TabScopedJob: Identifiable {
    let tab: JobsTab
    let job: Job

    var id: String { "\(tab.rawValue)-\(job.id.uuidString)" }
}

// MARK: - Tab Picker

struct JobsTabPicker: View {

    @Binding var selection: JobsTab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(JobsTab.allCases) { tab in
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        selection = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundColor(selection == tab ? AppTheme.textPrimary : AppTheme.textSecondary)
                        .background {
                            if selection == tab {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(AppTheme.surface)
                                    .shadow(color: AppTheme.shadow, radius: 3, y: 1)
                                    .matchedGeometryEffect(id: "selectedTab", in: namespace)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(3)
        .background(AppTheme.surfaceMuted, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

// MARK: - Job Card

struct DarkJobCard: View {

    let job: Job
    /// The real tracker status, shown as the badge
    let status: ApplicationStatus?
    /// The bookmark icon only reflects this, not the status
    let isBookmarked: Bool
    let onBookmarkTap: () -> Void

    private var isSaved: Bool { isBookmarked }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Largest text sizes: controls on top, text gets the full width
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 12) {
                        companyIcon
                        Spacer(minLength: 0)
                        if let matchScore = job.matchScore {
                            DarkMatchRing(score: matchScore)
                                .accessibilityLabel("Quick match \(matchScore) percent")
                        }
                        bookmarkButton
                    }
                    textColumn
                }
            } else {
                HStack(alignment: .top, spacing: 14) {
                    companyIcon
                    textColumn
                    VStack(spacing: 10) {
                        bookmarkButton
                        if let matchScore = job.matchScore {
                            // The quick word-overlap match (Optimize has the detailed score)
                            VStack(spacing: 3) {
                                DarkMatchRing(score: matchScore)
                                Text("Quick match")
                                    .font(.caption2)
                                    .foregroundColor(AppTheme.textTertiary)
                                    .fixedSize()
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Quick match \(matchScore) percent")
                        }
                    }
                }
            }
        }
        .card(padding: 16, cornerRadius: 18)
    }

    // Company icon, tinted by the match
    private var companyIcon: some View {
        Image(systemName: "building.2.fill")
            .font(.title3)
            .foregroundColor(job.matchScore.map(AppTheme.scoreColor) ?? AppTheme.accent)
            .frame(width: 48, height: 48)
            .background(
                job.matchScore.map(AppTheme.scoreSoftColor) ?? AppTheme.accentSoft,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .accessibilityHidden(true)
    }

    private var textColumn: some View {
        VStack(alignment: .leading, spacing: 4) {

            Text(job.title)
                .font(.headline)
                .foregroundColor(AppTheme.textPrimary)
                .lineLimit(typeSize.isAccessibilitySize ? 5 : 3)
                .fixedSize(horizontal: false, vertical: true)

            if let matchScore = job.matchScore, matchScore >= 85 {
                Text("TOP MATCH")
                    .font(.caption2.weight(.bold))
                    .tracking(0.5)
                    .foregroundColor(AppTheme.success)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(AppTheme.successSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Text(job.company)
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)

            Text(job.location)
                .font(.footnote)
                .foregroundColor(AppTheme.textTertiary)
                .padding(.bottom, 6)

            // Real metadata from the posting (shown only when Adzuna provides it)
            if status != nil || job.experienceLabel != nil || job.contractLabel != nil || job.postedAgoText != nil {
                ChipFlowLayout(spacing: 6) { tags }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bookmarkButton: some View {
        Button(action: {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onBookmarkTap()
        }) {
            Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                .font(.body.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundColor(isSaved ? AppTheme.accent : AppTheme.textTertiary)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(isSaved ? "Remove from tracker" : "Save to tracker")
    }

    @ViewBuilder
    private var tags: some View {
        if let status {
            StatusBadge(status: status)
        }
        // One posting tag fits beside the date: experience wins over contract
        if let experience = job.experienceLabel {
            DarkTag(text: experience, teal: false)
        } else if let contract = job.contractLabel {
            DarkTag(text: contract, teal: false)
        }
        if let postedAgo = job.postedAgoText {
            DarkTag(text: postedAgo, teal: true)
        }
    }
}

// MARK: - Tag

struct DarkTag: View {
    let text: String
    /// Teal for freshness ("2d ago"); neutral otherwise
    let teal: Bool

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundColor(teal ? AppTheme.teal : AppTheme.textSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(teal ? AppTheme.tealSoft : AppTheme.surfaceMuted, in: Capsule())
            .fixedSize()
    }
}

// MARK: - Match Ring

struct DarkMatchRing: View {

    let score: Int
    var size: CGFloat = 42
    var lineWidth: CGFloat = 4
    var isLoading = false
    /// Animate from this score (e.g. before → after) instead of from zero
    var from: Int? = nil
    /// Called when the ring reaches `score` (e.g. for a haptic)
    var onReveal: (() -> Void)? = nil

    @State private var progress: CGFloat = 0
    @State private var shown: Int?
    @State private var spin = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .stroke(AppTheme.surfaceMuted, lineWidth: lineWidth)

            if isLoading {
                // Spinner instead of a (possibly stale) number
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(
                        AppTheme.accent,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(spin ? 270 : -90))
                    .onAppear {
                        spin = false
                        withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                            spin = true
                        }
                    }
            } else {
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        AppTheme.scoreColor(shown ?? score),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                // Sized to the ring, which has a fixed size
                Text("\(shown ?? score)%")
                    .font(.system(size: max(10, size * 0.24), weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(AppTheme.textPrimary)
                    .contentTransition(.numericText(value: Double(shown ?? score)))
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .onAppear {
            guard !isLoading else { return }
            if let from, from != score {
                progress = CGFloat(from) / 100
                shown = from
                reveal(after: 0.35)
            } else {
                reveal(after: 0)
            }
        }
        // Animate from the previous value to the new one (not from zero)
        .onChange(of: score) { _, _ in
            reveal(after: 0)
        }
    }

    private func reveal(after delay: Double) {
        guard !reduceMotion else {
            progress = CGFloat(score) / 100
            shown = score
            onReveal?()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            withAnimation(.easeInOut(duration: from == nil ? 1.0 : 1.2)) {
                progress = CGFloat(score) / 100
                shown = score
            }
            if onReveal != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { onReveal?() }
            }
        }
    }

    private var accessibilityText: String {
        if isLoading { return "Calculating score" }
        if let from, from != score { return "Score \(from) before, \(score) after" }
        return "Match score \(score) percent"
    }
}

// MARK: - Skeleton Card

struct DarkSkeletonCard: View {

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.surfaceMuted)
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 9) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(AppTheme.surfaceMuted)
                    .frame(height: 12)
                    .frame(maxWidth: .infinity)

                RoundedRectangle(cornerRadius: 6)
                    .fill(AppTheme.surfaceMuted)
                    .frame(height: 10)
                    .frame(maxWidth: 160)

                RoundedRectangle(cornerRadius: 6)
                    .fill(AppTheme.surfaceMuted)
                    .frame(height: 9)
                    .frame(maxWidth: 100)

                HStack(spacing: 6) {
                    Capsule()
                        .fill(AppTheme.surfaceMuted)
                        .frame(width: 58, height: 18)
                    Capsule()
                        .fill(AppTheme.surfaceMuted)
                        .frame(width: 84, height: 18)
                }
                .padding(.top, 4)
            }
        }
        .shimmering()
        .card(padding: 16, cornerRadius: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading job")
    }
}

// MARK: - Shimmer

struct ShimmerModifier: ViewModifier {

    @State private var phase: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, AppTheme.shimmer, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.6)
                    .offset(x: -geo.size.width * 0.6 + phase * geo.size.width * 1.6)
                }
                .allowsHitTesting(false)
                .opacity(reduceMotion ? 0 : 1)
            )
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
    }
}

extension View {
    func shimmering() -> some View {
        modifier(ShimmerModifier())
    }
}

// MARK: - Error View

struct DarkErrorView: View {
    let message: String
    let retryAction: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundColor(AppTheme.textTertiary)
                .accessibilityHidden(true)

            Text("Couldn't load jobs")
                .font(.headline)
                .foregroundColor(AppTheme.textPrimary)

            Text(message)
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: retryAction) {
                Label("Retry", systemImage: "arrow.clockwise")
            }
            .buttonStyle(SecondaryButtonStyle())
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 28, cornerRadius: 18)
    }
}

// MARK: - Empty View

struct DarkEmptyView: View {
    var icon: String = "briefcase.fill"
    var title: String = "No matches found"
    var message: String = "Try uploading a different resume or check back later."
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.largeTitle)
                .foregroundColor(AppTheme.textTertiary)
                .accessibilityHidden(true)

            Text(title)
                .font(.headline)
                .foregroundColor(AppTheme.textPrimary)
                .multilineTextAlignment(.center)

            Text(message)
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .card(padding: 32, cornerRadius: 18)
    }
}

// MARK: - Inline Banner

struct DarkInlineBanner: View {
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var onDismiss: (() -> Void)? = nil
    /// The action is running: shows progress in place of the button
    var isBusy = false
    var busyTitle = "Loading…"

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundColor(AppTheme.danger)
                .accessibilityHidden(true)

            Text(message)
                .font(.footnote)
                .foregroundColor(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            if isBusy {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(AppTheme.accent)
                    Text(busyTitle)
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(AppTheme.textSecondary)
                }
            } else if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppTheme.accent)
            }

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(AppTheme.textTertiary)
                        .frame(minWidth: 28, minHeight: 28)
                }
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(14)
        .background(AppTheme.dangerSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        JobListView(country: "in", selectedTab: .constant(.allJobs))
    }
    .environmentObject(AppRouter())
    .environmentObject(MatchedJobsViewModel())
    .environmentObject(AllJobsViewModel())
}
