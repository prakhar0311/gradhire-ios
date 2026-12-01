import SwiftUI

// MARK: - Home (Dashboard)

struct HomeView: View {

    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var tracker: TrackerStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var resumeManager: ResumeManager
    @EnvironmentObject private var matchedJobs: MatchedJobsViewModel
    @EnvironmentObject private var dashboard: DashboardViewModel

    @State private var showGoalEditor = false
    @State private var goalError = false
    @State private var since: Date?

    private var isSignedIn: Bool { tracker.isSignedIn }

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    greeting

                    if isNewUser {
                        NewUserCard()
                    } else {
                        dashboardSections
                    }

                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: isNewUser)
            }
            .refreshable { await refreshAll() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                AccountButton()
            }
        }
        .onAppear {
            if since == nil { since = dashboard.sinceLastVisit(for: auth.user?.id.uuidString ?? "guest") }
            dashboard.scheduleRefresh(accountResumeId: resumeManager.accountResumeId(for: auth.user?.id))
        }
        .onChange(of: auth.user?.id) { _, id in
            since = dashboard.sinceLastVisit(for: id?.uuidString ?? "guest")
            dashboard.scheduleRefresh(accountResumeId: resumeManager.accountResumeId(for: id))
        }
        .sheet(isPresented: $showGoalEditor) {
            WeeklyGoalEditor(current: dashboard.data.weeklyGoal) { goal in
                Task { goalError = !(await dashboard.setWeeklyGoal(goal)) }
            }
            .presentationDetents([.height(320)])
            .presentationDragIndicator(.visible)
        }
        .alert("Couldn't save your goal", isPresented: $goalError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and try again.")
        }
    }

    /// A brand-new account: no resume anywhere and nothing tracked yet. One
    /// clear next step instead of a page of empty sections.
    private var isNewUser: Bool {
        resumeManager.availability == .none
            && tracker.items.isEmpty
    }

    @ViewBuilder
    private var dashboardSections: some View {
        GraceNoticeCard()
        ResumeCardSection(
            readiness: readiness,
            readinessLoading: readinessLoading,
            isSignedIn: isSignedIn
        )
        if isSignedIn {
            // Premium is only offered once the user has a resume and matches
            PlanCard(canOffer: resumeManager.hasResume && !matches.isEmpty)
            SavedResumesSection()
        }
        PipelineSection()
        ThisWeekSection(showGoalEditor: $showGoalEditor)
        FollowUpsSection()
        NewMatchesSection(matches: newMatches, totalMatches: matches.count, phase: matchesPhase)
        SkillGapsContainer(
            resumeId: resumeManager.accountResumeId(for: auth.user?.id),
            matchCount: matches.count,
            phase: matchesPhase
        )
        RecentActivitySection()
    }

    private func refreshAll() async {
        async let resumes: Void = resumeManager.reloadAccount()
        async let trackerSync: Void = tracker.sync()
        async let serverData: Void = dashboard.refresh(
            accountResumeId: resumeManager.accountResumeId(for: auth.user?.id)
        )
        if matchedJobs.hasResume {
            await matchedJobs.refresh()
        }
        _ = await (resumes, trackerSync, serverData)
    }

    // MARK: Matches (this device first, then the account)

    /// Matches loaded on this device win; otherwise the account's stored ones.
    private var matches: [DashboardMatch] {
        if matchedJobs.hasLoaded {
            return matchedJobs.jobs.map { DashboardMatch(job: $0) }.sorted { $0.score > $1.score }
        }
        return isSignedIn ? dashboard.data.matches : []
    }

    private var matchesPhase: MatchesPhase {
        if matchedJobs.hasLoaded { return .loaded }
        if isSignedIn && !dashboard.data.matches.isEmpty { return .loaded }

        switch matchedJobs.state {
        case .loading:
            return .loading
        case .failed:
            if isSignedIn && dashboard.matchesStatus == .loading { return .loading }
            return .failed { matchedJobs.retry() }
        default:
            if matchedJobs.hasResume { return .loading }
            if isSignedIn && dashboard.matchesStatus == .loading && !dashboard.hasData { return .loading }
            if isSignedIn && dashboard.matchesStatus == .failed && resumeManager.activeResume != nil {
                return .failed {
                    dashboard.scheduleRefresh(accountResumeId: resumeManager.accountResumeId(for: auth.user?.id))
                }
            }
            return .noResume
        }
    }

    private var newMatches: [DashboardMatch] {
        let cutoff = since ?? .distantPast
        return Array(
            matches
                .filter { ($0.postedAt ?? .distantPast) > cutoff }
                .sorted { $0.score > $1.score }
                .prefix(3)
        )
    }

    /// The average of the top 10 quick-match scores (same as the backend).
    private var readiness: Int? {
        if matchedJobs.hasLoaded {
            let top = matchedJobs.jobs.compactMap(\.matchScore).sorted(by: >).prefix(10)
            guard !top.isEmpty else { return nil }
            return Int((Double(top.reduce(0, +)) / Double(top.count)).rounded())
        }
        // The stored value, for the active saved resume only (an original's
        // is the quick-match average; a tailored version's is a job score)
        guard isSignedIn, let active = resumeManager.activeResume, active.kind == .original else { return nil }
        return active.readinessScore
    }

    private var readinessLoading: Bool {
        readiness == nil && matchedJobs.hasResume && !matchedJobs.hasLoaded && !isFailed(matchedJobs.state)
    }

    private func isFailed(_ state: JobsLoadState) -> Bool {
        if case .failed = state { return true }
        return false
    }

    // MARK: Greeting

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Hi \(firstName) 👋")
                .font(.largeTitle.bold())
                .foregroundColor(AppTheme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            Text(isSignedIn ? "Here's where your job search stands" : "Find and land your first role")
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }

    private var firstName: String {
        guard let name = auth.user?.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            return "there"
        }
        return name.split(separator: " ").first.map(String.init) ?? name
    }

}

// MARK: - New User

/// First visit for a new account: one primary action.
private struct NewUserCard: View {

    @EnvironmentObject private var router: AppRouter

    var body: some View {
        DashboardCard {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.title2.weight(.semibold))
                    .foregroundColor(AppTheme.accent)
                    .frame(width: 52, height: 52)
                    .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)

                Text("Upload your resume to get matched jobs")
                    .font(.title3.bold())
                    .foregroundColor(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("We'll match it to fresher roles, score how ready it is, and show you which skills to add. Your progress will appear here.")
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                DashboardButton(title: "Upload Resume", icon: "arrow.up.doc.fill", prominent: true) {
                    router.show(.resume)
                }

                Button("Or browse all new grad jobs") {
                    router.jobsTab = .allJobs
                    router.show(.jobs)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppTheme.accent)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Matches Phase

enum MatchesPhase {
    case loading
    case loaded
    case failed(retry: () -> Void)
    case noResume
}

// MARK: - Resume Card

private struct ResumeCardSection: View {

    let readiness: Int?
    let readinessLoading: Bool
    let isSignedIn: Bool

    // Everything here comes from ResumeManager, the same source as "Your
    // saved resumes", For You and the limits, so it changes the moment a
    // resume is saved, renamed, deleted or made active
    @EnvironmentObject private var resumeManager: ResumeManager
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dynamicTypeSize) private var typeSize

    private var title: String? {
        if let active = resumeManager.activeResume { return active.displayTitle }
        return resumeManager.pdfData != nil ? (resumeManager.fileName ?? "Your resume") : nil
    }

    var body: some View {
        DashboardCard(title: "YOUR RESUME") {
            if let title {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
                layout {
                    VStack(spacing: 4) {
                        DarkMatchRing(score: readiness ?? 0, size: 64, lineWidth: 6, isLoading: readinessLoading)
                            .opacity(readiness == nil && !readinessLoading ? 0.35 : 1)
                        Text("Quick match")
                            .font(.caption2)
                            .foregroundColor(AppTheme.textTertiary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(readiness.map { "Quick match \($0) out of 100" } ?? "Quick match not available yet")

                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(.headline)
                            .foregroundColor(AppTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundColor(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if isSignedIn {
                            Text(tailoredText)
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(AppTheme.accent)
                        }
                    }
                    Spacer(minLength: 0)
                }

                DashboardButton(title: "Upload new", icon: "arrow.up.doc", prominent: false) {
                    router.show(.resume)
                }
                .padding(.top, 4)

                Text("Quick match is the average match of your top 10 jobs. Tailor your resume for a job to see its detailed score.")
                    .font(.caption)
                    .foregroundColor(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

            } else if isSignedIn && resumeManager.availability == .loading {
                SkeletonLines(count: 3)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Upload your resume to get matched to jobs and see how well you match.")
                        .font(.subheadline)
                        .foregroundColor(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    DashboardButton(title: "Upload resume", icon: "arrow.up.doc.fill", prominent: true) {
                        router.show(.resume)
                    }
                }
            }
        }
    }

    private var subtitle: String {
        guard let active = resumeManager.activeResume else {
            return isSignedIn ? "Not saved to your account yet" : "For this session only"
        }
        let date = active.createdAt.formatted(.dateTime.day().month(.abbreviated))
        return "Active · \(active.typeLabel) · added \(date)"
    }

    /// Versions of the active resume's original.
    private var tailoredText: String {
        guard let active = resumeManager.activeResume else {
            return "Save it to your account to keep tailored versions"
        }
        let originalId = active.kind == .original ? active.id : active.parentResumeId
        let count = resumeManager.savedResumes.filter { $0.isVersion && $0.parentResumeId == originalId }.count
        return count == 0 ? "No tailored versions yet" : "\(count) tailored version\(count == 1 ? "" : "s")"
    }
}

// MARK: - Pipeline

private struct PipelineSection: View {

    @EnvironmentObject private var tracker: TrackerStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        DashboardCard(title: "APPLICATION PIPELINE") {
            if tracker.items.isEmpty && !tracker.hasSynced && tracker.isSyncing {
                SkeletonLines(count: 2)
            } else {
                // Two columns at the largest text sizes, so labels fit
                let columns = typeSize.isAccessibilitySize ? 2 : 3
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                    ForEach(ApplicationStatus.allCases, id: \.self) { status in
                        tile(status)
                    }
                }

                if tracker.items.isEmpty {
                    DashboardButton(title: "Find your first job", icon: "magnifyingglass", prominent: false) {
                        router.jobsTab = .allJobs
                        router.show(.jobs)
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    /// The Saved tile counts every saved (bookmarked) job and opens the
    /// tracker's Saved list, so the two numbers always match.
    private func tile(_ status: ApplicationStatus) -> some View {
        let filter: TrackerFilter = status == .saved ? .bookmarked : .status(status)
        let count = tracker.items(matching: filter).count
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            router.trackerFilter = filter
            router.show(.tracker)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(count)")
                    .font(.title2.bold())
                    .monospacedDigit()
                    .foregroundColor(count == 0 ? AppTheme.textTertiary : AppTheme.textPrimary)
                    .contentTransition(.numericText())
                HStack(spacing: 4) {
                    Image(systemName: status.icon)
                        .font(.caption2.weight(.bold))
                        .imageScale(.small)
                    Text(status.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundColor(status.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(status.softColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(status.title): \(count). Show in tracker")
    }
}

// MARK: - This Week

private struct ThisWeekSection: View {

    @Binding var showGoalEditor: Bool

    @EnvironmentObject private var tracker: TrackerStore
    @EnvironmentObject private var dashboard: DashboardViewModel

    private var appliedThisWeek: Int {
        guard let week = Calendar.current.dateInterval(of: .weekOfYear, for: Date()) else { return 0 }
        return tracker.items.filter { item in
            guard item.status.hasApplied, let appliedAt = item.appliedAt else { return false }
            return week.contains(appliedAt)
        }.count
    }

    var body: some View {
        DashboardCard(title: "THIS WEEK") {
            HStack(spacing: 16) {
                if let goal = dashboard.data.weeklyGoal {
                    GoalRing(value: appliedThisWeek, goal: goal)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("\(appliedThisWeek) application\(appliedThisWeek == 1 ? "" : "s")")
                        .font(.title3.bold())
                        .foregroundColor(AppTheme.textPrimary)
                        .contentTransition(.numericText())
                    Text(goalText)
                        .font(.footnote)
                        .foregroundColor(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)

                if dashboard.goalStatus == .failed && !dashboard.hasData {
                    Button("Retry") { dashboard.retryGoal() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppTheme.accent)
                } else {
                    Button(dashboard.data.weeklyGoal == nil ? "Set goal" : "Edit") {
                        showGoalEditor = true
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppTheme.accent)
                    .disabled(dashboard.goalStatus == .loading && !dashboard.hasData)
                    .accessibilityLabel(dashboard.data.weeklyGoal == nil ? "Set a weekly goal" : "Edit weekly goal")
                }
            }
        }
    }

    private var goalText: String {
        guard let goal = dashboard.data.weeklyGoal else { return "Applied since Monday. Set an optional weekly goal." }
        if appliedThisWeek >= goal { return "Goal of \(goal) reached. Nice work! 🎉" }
        let left = goal - appliedThisWeek
        return "\(left) more to reach your goal of \(goal)"
    }
}

private struct GoalRing: View {

    let value: Int
    let goal: Int

    @State private var progress: CGFloat = 0

    private var target: CGFloat { min(CGFloat(value) / CGFloat(max(goal, 1)), 1) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(AppTheme.surfaceMuted, lineWidth: 6)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(AppTheme.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            // Sized to the ring, which has a fixed size
            Text("\(value)/\(goal)")
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(AppTheme.textPrimary)
        }
        .frame(width: 58, height: 58)
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { progress = target } }
        .onChange(of: target) { _, newValue in withAnimation(.easeOut(duration: 0.5)) { progress = newValue } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) of \(goal) applications this week")
    }
}

private struct WeeklyGoalEditor: View {

    let current: Int?
    let onSave: (Int?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var goal = 5

    var body: some View {
        VStack(spacing: 18) {
            Text("Weekly goal")
                .font(.title3.bold())
                .foregroundColor(AppTheme.textPrimary)
                .padding(.top, 24)

            Text("How many jobs do you want to apply to each week?")
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)

            Stepper(value: $goal, in: 1...50) {
                Text("\(goal) application\(goal == 1 ? "" : "s") a week")
                    .font(.headline)
                    .foregroundColor(AppTheme.textPrimary)
            }
            .padding(14)
            .background(AppTheme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            DashboardButton(title: "Save Goal", prominent: true) {
                onSave(goal)
                dismiss()
            }

            if current != nil {
                Button("Turn off goal") {
                    onSave(nil)
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppTheme.danger)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.surface.ignoresSafeArea())
        .onAppear { goal = current ?? 5 }
    }
}

// MARK: - Follow-ups

private struct FollowUpsSection: View {

    @EnvironmentObject private var tracker: TrackerStore

    private var due: [TrackedApplication] {
        tracker.items
            .filter { $0.isFollowUpDue() }
            .sorted { ($0.appliedAt ?? .distantPast) < ($1.appliedAt ?? .distantPast) }
    }

    var body: some View {
        let due = due
        DashboardCard(title: "FOLLOW-UPS DUE") {
            if due.isEmpty {
                EmptyLine(icon: "checkmark.circle", text: "You're all caught up. Applications waiting 7+ days show up here.")
            } else {
                ForEach(due.prefix(3)) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.snapshot.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(AppTheme.textPrimary)
                                .lineLimit(2)
                            Text("\(item.snapshot.company) · applied \(TrackerRow.relative(item.appliedAt ?? Date()))")
                                .font(.caption)
                                .foregroundColor(AppTheme.textSecondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 6)

                        NavigationLink(destination: TrackerDetailView(jobId: item.jobId)) {
                            Text("Open")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(AppTheme.surfaceMuted, in: Capsule())
                                .foregroundColor(AppTheme.textPrimary)
                        }

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation { tracker.markFollowedUp(item.jobId) }
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.footnote.weight(.bold))
                                .frame(width: 32, height: 32)
                                .background(AppTheme.successSoft, in: Circle())
                                .foregroundColor(AppTheme.success)
                        }
                        .accessibilityLabel("Mark followed up")
                    }
                    .padding(.vertical, 2)
                }
                if due.count > 3 {
                    Text("and \(due.count - 3) more in your tracker")
                        .font(.caption)
                        .foregroundColor(AppTheme.textTertiary)
                }
            }
        }
    }
}

// MARK: - New Matches

private struct NewMatchesSection: View {

    let matches: [DashboardMatch]
    let totalMatches: Int
    let phase: MatchesPhase

    @EnvironmentObject private var router: AppRouter
    @StateObject private var backend = BackendStatus.shared

    var body: some View {
        DashboardCard(title: "NEW MATCHES FOR YOU", actionTitle: totalMatches > 0 ? "See all" : nil, onAction: seeAll) {
            switch phase {
            case .loading:
                if backend.isWaking {
                    WakingNotice()
                }
                SkeletonLines(count: 3)
            case .failed(let retry):
                RetryLine(text: "Couldn't load your matches.", retry: retry)
            case .noResume:
                EmptyLine(icon: "doc.text.magnifyingglass", text: "Upload your resume to see jobs matched to your skills.")
            case .loaded:
                if matches.isEmpty {
                    EmptyLine(icon: "sparkles", text: "No new matches since your last visit. Check back tomorrow.")
                } else {
                    ForEach(matches) { match in
                        NavigationLink(destination: JobDetailView(job: match.job)) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(match.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(AppTheme.textPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(match.company)
                                        .font(.footnote)
                                        .foregroundColor(AppTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                DarkMatchRing(score: match.score, size: 38, lineWidth: 3.5)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func seeAll() {
        router.jobsTab = .forYou
        router.show(.jobs)
    }
}

// MARK: - Skill Gaps

/// Premium: skill gaps from the backend (which only serves them to Premium
/// users). Free users and guests see the feature, locked.
private struct SkillGapsContainer: View {

    let resumeId: UUID?
    let matchCount: Int
    let phase: MatchesPhase

    @ObservedObject private var store = SubscriptionStore.shared
    @State private var insights: SkillGapInsights?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        if store.isPremium {
            SkillGapSection(insights: insights, phase: effectivePhase)
                .task(id: "\(resumeId?.uuidString ?? "-")|\(matchCount)|\(attempt)") { await load() }
        } else {
            LockedSkillGapCard()
        }
    }

    private var effectivePhase: MatchesPhase {
        guard resumeId != nil else { return phase }
        if case .loaded = phase {
            if failed { return .failed { attempt += 1 } }
            return insights == nil ? .loading : .loaded
        }
        return phase
    }

    private func load() async {
        guard let resumeId, case .loaded = phase, let token = await store.accessToken() else { return }
        do {
            insights = try await APIService.shared.skillGaps(resumeId: resumeId, accessToken: token)
            failed = false
        } catch is CancellationError {
            return
        } catch let limit as PlanLimitError where limit.code == .premiumRequired {
            // The plan just ended; show it locked
            store.refresh()
        } catch {
            failed = true
        }
    }
}

private struct SkillGapSection: View {

    let insights: SkillGapInsights?
    let phase: MatchesPhase

    private var gaps: [(skill: String, count: Int)] {
        (insights?.gaps ?? []).map { (skill: $0.skill, count: $0.count) }
    }

    private var matchTotal: Int { insights?.matches ?? 0 }

    var body: some View {
        DashboardCard(title: "SKILL GAPS") {
            switch phase {
            case .loading:
                SkeletonLines(count: 3)
            case .failed(let retry):
                RetryLine(text: "Couldn't load skill insights.", retry: retry)
            case .noResume:
                EmptyLine(icon: "chart.bar", text: "Skill insights appear once your resume is matched to jobs.")
            case .loaded:
                let gaps = gaps
                if gaps.isEmpty {
                    EmptyLine(icon: "checkmark.seal", text: "Your resume covers the skills your matches ask for.")
                } else {
                    let maxCount = gaps.first?.count ?? 1
                    ForEach(gaps, id: \.skill) { gap in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(gap.skill)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(AppTheme.textPrimary)
                                Spacer()
                                Text("in \(gap.count) of \(matchTotal) matches")
                                    .font(.caption)
                                    .foregroundColor(AppTheme.textSecondary)
                            }
                            GeometryReader { geo in
                                Capsule()
                                    .fill(AppTheme.surfaceMuted)
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(AppTheme.accent)
                                            .frame(width: geo.size.width * CGFloat(gap.count) / CGFloat(max(maxCount, 1)))
                                    }
                            }
                            .frame(height: 6)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(gap.skill) appears in \(gap.count) of your \(matchTotal) matches")
                    }
                    if let top = gaps.first {
                        Text("\(top.skill) appears in \(top.count) of your matches. Adding it (if you have it) could raise your scores.")
                            .font(.caption)
                            .foregroundColor(AppTheme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                }
            }
        }
    }
}

// MARK: - Recent Activity

private struct RecentActivitySection: View {

    @EnvironmentObject private var dashboard: DashboardViewModel
    @EnvironmentObject private var tracker: TrackerStore
    @EnvironmentObject private var resumeManager: ResumeManager
    @EnvironmentObject private var auth: AuthViewModel

    var body: some View {
        DashboardCard(title: "RECENT ACTIVITY") {
            if dashboard.activityStatus == .loading && !dashboard.hasData {
                SkeletonLines(count: 3)
            } else if dashboard.activityStatus == .failed && dashboard.data.activity.isEmpty {
                RetryLine(text: "Couldn't load your activity.") {
                    dashboard.scheduleRefresh(accountResumeId: resumeManager.accountResumeId(for: auth.user?.id))
                }
            } else if dashboard.data.activity.isEmpty {
                EmptyLine(icon: "clock", text: "Saving, applying and tailoring resumes will show up here.")
            } else {
                ForEach(dashboard.data.activity) { item in
                    if let jobId = item.jobId, tracker.item(for: jobId) != nil {
                        NavigationLink(destination: TrackerDetailView(jobId: jobId)) {
                            row(item)
                        }
                        .buttonStyle(.plain)
                    } else {
                        row(item)
                    }
                }
            }
        }
    }

    private func row(_ item: ActivityItem) -> some View {
        return HStack(spacing: 10) {
            Image(systemName: item.status?.icon ?? "wand.and.stars")
                .font(.caption.weight(.semibold))
                .foregroundColor(item.status?.color ?? AppTheme.accent)
                .frame(width: 30, height: 30)
                .background(item.status?.softColor ?? AppTheme.accentSoft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppTheme.textPrimary)
                    .lineLimit(2)
                if !item.detail.isEmpty {
                    Text(item.detail)
                        .font(.caption)
                        .foregroundColor(AppTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            Text(TrackerRow.relative(item.date))
                .font(.caption)
                .foregroundColor(AppTheme.textTertiary)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Building Blocks

struct DashboardCard<Content: View>: View {

    var title: String? = nil
    var actionTitle: String? = nil
    var onAction: () -> Void = {}
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if title != nil || actionTitle != nil {
                HStack {
                    if let title {
                        Text(title)
                            .sectionLabelStyle()
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer()
                    if let actionTitle {
                        Button(actionTitle, action: onAction)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(AppTheme.accent)
                    }
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18, cornerRadius: 18)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

struct DashboardButton: View {

    let title: String
    var icon: String? = nil
    let prominent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .foregroundColor(prominent ? AppTheme.onAccent : AppTheme.textPrimary)
            .background(
                prominent ? AppTheme.accent : AppTheme.surfaceMuted,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }
}

struct SkeletonLines: View {

    let count: Int
    @State private var shimmer = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 6)
                    .fill(AppTheme.surfaceMuted)
                    .opacity(shimmer ? 0.55 : 1)
                    .frame(height: 14)
                    .frame(maxWidth: index == count - 1 ? 180 : .infinity, alignment: .leading)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { shimmer = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

struct EmptyLine: View {

    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundColor(AppTheme.textTertiary)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct RetryLine: View {

    let text: String
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundColor(AppTheme.danger)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Retry", action: retry)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppTheme.accent)
        }
    }
}
