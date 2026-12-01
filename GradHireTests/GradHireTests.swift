//
//  GradHireTests.swift
//  GradHireTests
//
//  Created by Prakhar Ghirnikar on 27/01/26.
//

import Foundation
import Testing
@testable import GradHire

// MARK: - Test Doubles

/// No network: every server call fails as if offline.
private struct OfflineApplications: ApplicationRepository {
    func fetchApplications() async throws -> [ApplicationRecord] { throw URLError(.notConnectedToInternet) }
    func createApplication(_ application: NewApplication) async throws -> ApplicationRecord { throw URLError(.notConnectedToInternet) }
    func updateApplication(id: UUID, changes: ApplicationChanges) async throws -> ApplicationRecord { throw URLError(.notConnectedToInternet) }
    func deleteApplication(id: UUID) async throws { throw URLError(.notConnectedToInternet) }
    func upsertApplication(_ application: ApplicationUpsert) async throws -> ApplicationRecord { throw URLError(.notConnectedToInternet) }
    func deleteApplication(userId: UUID, jobId: UUID) async throws { throw URLError(.notConnectedToInternet) }
    func ensureJob(id: UUID, snapshot: JobSnapshot) async throws { throw URLError(.notConnectedToInternet) }
    func fetchEvents(applicationId: UUID) async throws -> [ApplicationEventRecord] { [] }
}

/// An account with fixed saved resumes and limits.
private struct FixedResumes: ResumeRepository {
    var list: [SavedResumeRecord]
    var limits = ResumeLimits.standard

    func fetchResumes() async throws -> [ResumeRecord] { [] }
    func fetchResumeList() async throws -> [SavedResumeRecord] { list }
    func fetchResumeText(id: UUID) async throws -> String? { "Resume text" }
    func createResume(_ resume: NewResume) async throws -> ResumeRecord { throw URLError(.notConnectedToInternet) }
    func renameResume(id: UUID, title: String) async throws {}
    func deleteResume(id: UUID) async throws {}
    func fetchActiveResumeId(userId: UUID) async throws -> UUID? { list.first?.id }
    func setActiveResumeId(_ id: UUID?, userId: UUID) async throws {}
    func fetchLimits() async throws -> ResumeLimits { limits }
    func uploadResumeFile(_ data: Data, fileName: String) async throws -> String { "user/\(fileName)" }
    func signedURL(forPath path: String, expiresIn seconds: Int) async throws -> URL { URL(string: "https://example.com")! }
    func downloadResumeFile(atPath path: String) async throws -> Data { Data() }
    func deleteResumeFile(atPath path: String) async throws {}
    func fetchMatches(resumeId: UUID) async throws -> [JobMatchRecord] { [] }
    func fetchStoredMatches(resumeId: UUID) async throws -> [StoredMatchRecord] { [] }
}

private func job(_ title: String = "iOS Developer") -> Job {
    Job(id: UUID(), title: title, company: "Example", location: "Pune", description: "Build apps in Swift.",
        matchScore: nil, applyURL: "https://www.adzuna.in/details/1", postedAt: nil, contractTime: nil)
}

private func original(_ title: String, daysAgo: Double = 0) -> SavedResumeRecord {
    SavedResumeRecord(id: UUID(), kind: .original, parentResumeId: nil, title: title, filePath: nil,
                      readinessScore: nil, createdAt: Date().addingTimeInterval(-daysAgo * 86_400))
}

// MARK: - Badge / Status Mapping

@MainActor
struct StatusTests {

    @Test func everyStatusHasItsOwnTitleAndColor() {
        let titles = ApplicationStatus.allCases.map(\.title)
        #expect(titles == ["Saved", "Applied", "Interviewing", "Offer", "Rejected"])
        #expect(Set(ApplicationStatus.allCases.map { "\($0.color)" }).count == ApplicationStatus.allCases.count)
    }

    @Test func appliedMeansAppliedOrLater() {
        #expect(!ApplicationStatus.saved.hasApplied)
        #expect(ApplicationStatus.applied.hasApplied)
        #expect(ApplicationStatus.interviewing.hasApplied)
        #expect(ApplicationStatus.offer.hasApplied)
        #expect(!ApplicationStatus.rejected.hasApplied)
    }

    /// The badge on job cards reads tracker.status(for:): it must follow
    /// every change, independent of the bookmark.
    @Test func trackerStatusFollowsChanges() {
        let tracker = signedInTracker()
        defer { tracker.authChanged(.signedOut) }

        let saved = job()
        #expect(tracker.bookmarkTapped(saved) == nil)
        #expect(tracker.status(for: saved.id) == .saved)
        #expect(tracker.isBookmarked(saved.id))

        for status in [ApplicationStatus.applied, .interviewing, .offer, .rejected] {
            tracker.setStatus(status, for: saved.id)
            #expect(tracker.status(for: saved.id) == status)
            #expect(tracker.isBookmarked(saved.id))
        }

        tracker.remove(saved.id)
        #expect(tracker.status(for: saved.id) == nil)
    }

    @Test func guestsCannotTrackJobs() {
        let tracker = TrackerStore(repository: OfflineApplications())
        let wanted = job()
        #expect(tracker.bookmarkTapped(wanted) == nil)
        #expect(tracker.status(for: wanted.id) == nil)
        #expect(tracker.signInPromptJob == wanted)
    }
}

private func signedInTracker() -> TrackerStore {
    let tracker = TrackerStore(repository: OfflineApplications())
    tracker.authChanged(.signedIn(AuthUser(id: UUID(), email: nil, name: "Test", provider: "email")))
    return tracker
}

// MARK: - Bookmarks

@MainActor
struct BookmarkTests {

    @Test func unbookmarkingASavedJobRemovesIt() {
        let tracker = signedInTracker()
        defer { tracker.authChanged(.signedOut) }
        let saved = job()
        _ = tracker.bookmarkTapped(saved)
        #expect(tracker.bookmarkTapped(saved) == nil)
        #expect(tracker.status(for: saved.id) == nil)
        #expect(!tracker.isBookmarked(saved.id))
    }

    @Test func savedJobWithNotesAsksBeforeRemoving() {
        let tracker = signedInTracker()
        defer { tracker.authChanged(.signedOut) }
        let saved = job()
        _ = tracker.bookmarkTapped(saved)
        tracker.setNotes("Referral from Sam", for: saved.id)
        guard case .removeWithNotes = tracker.bookmarkTapped(saved) else {
            Issue.record("Expected a remove-with-notes confirmation"); return
        }
        #expect(tracker.status(for: saved.id) == .saved)
    }

    @Test func unbookmarkingAnAppliedJobKeepsItsStatus() {
        let tracker = signedInTracker()
        defer { tracker.authChanged(.signedOut) }
        let applied = job()
        _ = tracker.bookmarkTapped(applied)
        tracker.setStatus(.interviewing, for: applied.id)
        guard case .unbookmark(_, let status) = tracker.bookmarkTapped(applied) else {
            Issue.record("Expected an unbookmark confirmation"); return
        }
        #expect(status == .interviewing)

        tracker.setBookmarked(false, for: applied.id)
        #expect(!tracker.isBookmarked(applied.id))
        #expect(tracker.status(for: applied.id) == .interviewing)
        #expect(tracker.items(matching: .bookmarked).isEmpty)
        #expect(tracker.items(matching: .status(.interviewing)).count == 1)

        // Bookmarking again keeps the status
        #expect(tracker.bookmarkTapped(applied) == nil)
        #expect(tracker.isBookmarked(applied.id))
        #expect(tracker.status(for: applied.id) == .interviewing)
    }

    @Test func didYouApplyYesTracksWithoutBookmarking() {
        let tracker = signedInTracker()
        defer { tracker.authChanged(.signedOut) }
        let untracked = job()
        tracker.answerApplyPrompt(untracked, applied: true)
        #expect(tracker.status(for: untracked.id) == .applied)
        #expect(!tracker.isBookmarked(untracked.id))
    }
}

// MARK: - Did You Apply?

@MainActor
struct ApplyPromptTests {

    @Test func asksAfterEveryApplyUntilApplied() {
        let tracker = signedInTracker()
        defer { tracker.authChanged(.signedOut) }
        let wanted = job()

        for _ in 0..<2 {
            tracker.applyOpened(wanted, externally: false)
            tracker.checkApplyPrompt(fromForeground: false)
            #expect(tracker.applyPrompt == wanted)
            tracker.answerApplyPrompt(wanted, applied: false)
            #expect(tracker.applyPrompt == nil)
        }

        tracker.applyOpened(wanted, externally: false)
        tracker.checkApplyPrompt(fromForeground: false)
        tracker.answerApplyPrompt(wanted, applied: true)
        #expect(tracker.status(for: wanted.id) == .applied)

        for status in [ApplicationStatus.applied, .interviewing, .offer, .rejected] {
            tracker.setStatus(status, for: wanted.id)
            tracker.applyOpened(wanted, externally: false)
            tracker.checkApplyPrompt(fromForeground: false)
            #expect(tracker.applyPrompt == nil)
        }
    }

    @Test func safariAsksOnlyAfterLeavingTheApp() {
        let tracker = signedInTracker()
        defer { tracker.authChanged(.signedOut) }
        let wanted = job()

        // Coming back to the foreground without an Apply tap: no prompt
        tracker.checkApplyPrompt(fromForeground: true)
        #expect(tracker.applyPrompt == nil)

        // Apply tapped but Safari never took over: no prompt
        tracker.applyOpened(wanted, externally: true)
        tracker.checkApplyPrompt(fromForeground: true)
        #expect(tracker.applyPrompt == nil)

        tracker.applyOpened(wanted, externally: true)
        tracker.appMovedToBackground()
        tracker.checkApplyPrompt(fromForeground: true)
        #expect(tracker.applyPrompt == wanted)
    }
}

// MARK: - Guest vs Signed In

@MainActor
struct SessionStateTests {

    @Test func guestResumeLivesInMemoryOnly() {
        let manager = ResumeManager()
        #expect(manager.availability == .none)

        manager.replace(pdfData: Data("pdf".utf8), text: "Resume", fileName: "Me.pdf")
        #expect(manager.availability == .available)
        #expect(manager.accountResumeId(for: UUID()) == nil)

        // Signing in carries the guest's upload over (to be saved)
        #expect(manager.signedIn(userId: UUID()))
        manager.signedOut()
        #expect(manager.availability == .none)
        #expect(manager.pdfData == nil)
        #expect(manager.resumeText == nil)
    }

    @Test func guestRecentSearchesAreNeverStored() {
        let search = JobSearchViewModel()
        let before = UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix("recent_searches_v1_") }
        search.text = "Swift"
        search.submit()
        #expect(search.recentSearches == ["Swift"])
        let after = UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix("recent_searches_v1_") }
        #expect(Set(before) == Set(after))
        search.signedOut()
        #expect(search.recentSearches.isEmpty)
    }

    @Test func signedInRecentSearchesAreRemovedOnSignOut() {
        let search = JobSearchViewModel()
        let user = UUID()
        search.signedIn(userId: user)
        search.text = "Python"
        search.submit()
        let key = "recent_searches_v1_" + user.uuidString
        #expect(UserDefaults.standard.stringArray(forKey: key) == ["Python"])
        search.signedOut()
        #expect(UserDefaults.standard.stringArray(forKey: key) == nil)
    }
}

// MARK: - Resume Limits

@MainActor
struct ResumeLimitTests {

    @Test func atTheLimitSavingIsRefusedBeforeUploading() async {
        let repository = FixedResumes(list: [original("A"), original("B", daysAgo: 1), original("C", daysAgo: 2)])
        let manager = ResumeManager(resumes: repository)
        _ = manager.signedIn(userId: UUID())
        await manager.reloadAccount()

        #expect(manager.originalCount == 3)
        #expect(manager.isAtOriginalLimit)
        await #expect(throws: ResumeSaveError.originalLimit) {
            try await manager.saveNewOriginal(pdfData: Data("pdf".utf8), text: "Resume", fileName: "New.pdf")
        }
        manager.signedOut()
    }

    @Test func belowTheLimitIsAllowed() async {
        let manager = ResumeManager(resumes: FixedResumes(list: [original("A")]))
        _ = manager.signedIn(userId: UUID())
        await manager.reloadAccount()
        #expect(!manager.isAtOriginalLimit)
        #expect(manager.activeResume?.title == "A")
        manager.signedOut()
    }

    @Test func serverLimitErrorsMapToFriendlyCases() {
        #expect(ResumeSaveError.from(NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "RESUME_LIMIT_ORIGINAL"])) == .originalLimit)
        #expect(ResumeSaveError.from(NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "RESUME_LIMIT_VERSION"])) == .versionLimit)
        #expect(ResumeSaveError.from(URLError(.timedOut)) == nil)
    }
}

// MARK: - Input Checks

@MainActor
struct InputTests {

    @Test func searchQueriesAreCleanedLikeTheServer() {
        #expect(JobSearchViewModel.clean("  iOS   developer ") == "iOS developer")
        #expect(JobSearchViewModel.clean("C++") == "C++")
        #expect(JobSearchViewModel.clean("<script>") == "script")
        #expect(JobSearchViewModel.clean("a") == nil)
        #expect(JobSearchViewModel.clean(String(repeating: "x", count: 150))?.count == 100)
    }

    @Test func experienceLabelShowsBatchOrYearsWhenKnown() throws {
        func decode(_ extra: String) throws -> Job {
            let json = #"{"id":"6F1C2A52-8D3E-4B7A-9C41-2F5E0D8B7A10","title":"Trainee","company":"A","location":"Pune","description":"d","applyURL":"https://x.com"\#(extra)}"#
            return try Job.decoder.decode(Job.self, from: Data(json.utf8))
        }
        #expect(try decode(#","batches":[2026,2025],"minYears":0"#).experienceLabel == "Batch 2025/2026")
        #expect(try decode(#","minYears":0.5"#).experienceLabel == "0–1 yrs")
        #expect(try decode(#","minYears":1"#).experienceLabel == "0–1 yrs")
        #expect(try decode(#","minYears":2"#).experienceLabel == nil)
        #expect(try decode("").experienceLabel == nil)
        // A malformed value never fails the list
        #expect(try decode(#","minYears":"one","batches":"2025""#).experienceLabel == nil)
    }

    @Test func onlyCompleteWebLinksCanBeOpened() {
        #expect(ApplyLinkButton<EmptyLabel>.applyURL("https://www.adzuna.in/details/1") != nil)
        #expect(ApplyLinkButton<EmptyLabel>.applyURL("  https://example.com/job  ") != nil)
        #expect(ApplyLinkButton<EmptyLabel>.applyURL("") == nil)
        #expect(ApplyLinkButton<EmptyLabel>.applyURL("not a url") == nil)
        #expect(ApplyLinkButton<EmptyLabel>.applyURL("javascript:alert(1)") == nil)
        #expect(ApplyLinkButton<EmptyLabel>.applyURL("https://") == nil)
    }
}

// MARK: - Analytics Events

@MainActor
struct AnalyticsEventTests {

    /// One of every event, with sample values.
    static let allEvents: [AnalyticsEvent] = [
        .appOpened, .guestContinued, .signInCompleted(provider: .apple), .signOut, .accountDeleted,
        .resumeUploaded(account: .guest), .resumeOptimized(scoreBefore: 48, scoreAfter: 71), .skillConfirmed,
        .resumeDownloaded(source: .optimize), .resumeSetActive, .jobsViewed(tab: .forYou),
        .jobSearch(queryLength: 6), .jobFilterUsed(filter: .sort), .jobDetailViewed, .jobSaved, .jobUnsaved,
        .applyTapped(source: .optimizedResume), .applicationMarkedApplied(source: .prompt),
        .trackerStatusChanged(newStatus: .interviewing), .limitReached(limit: .tailoredVersions),
        .errorShown(screen: .forYou, type: .offline),
        .themeChanged(theme: .dark),
        .paywallViewed(source: .skillsChecklist), .paywallDismissed(source: .optimizations),
        .premiumFeatureTapped(feature: .editIncluded), .purchaseStarted(product: .threeMonth),
        .purchaseCompleted(product: .monthly), .purchaseCancelled, .purchaseFailed, .restoreCompleted,
        .gracePeriodStarted,
    ]

    // Firebase reserves these names and prefixes
    static let reserved: Set<String> = [
        "ad_activeview", "ad_click", "ad_exposure", "ad_impression", "ad_query", "adunit_exposure", "app_clear_data",
        "app_exception", "app_install", "app_remove", "app_store_refund", "app_update", "app_upgrade", "error",
        "first_open", "first_visit", "in_app_purchase", "notification_dismiss", "notification_foreground",
        "notification_open", "notification_receive", "os_update", "screen_view", "session_start", "user_engagement",
    ]

    private static func isSnakeCase(_ text: String, max: Int) -> Bool {
        text.count <= max && text.range(of: "^[a-z][a-z0-9_]*$", options: .regularExpression) != nil
    }

    @Test func eventNamesAreValidAndUnique() {
        let names = Self.allEvents.map(\.name)
        #expect(Set(names).count == names.count)
        for name in names {
            #expect(Self.isSnakeCase(name, max: 40), "\(name)")
            #expect(!Self.reserved.contains(name), "\(name)")
            #expect(!["firebase_", "google_", "ga_"].contains { name.hasPrefix($0) }, "\(name)")
        }
    }

    /// No free text can reach Analytics: every value is a number or one of
    /// the fixed snake_case values.
    @Test func parametersHoldOnlyFixedValuesOrNumbers() {
        for event in Self.allEvents {
            for (key, value) in event.parameters {
                #expect(Self.isSnakeCase(key, max: 40), "\(event.name).\(key)")
                if let text = value as? String {
                    #expect(Self.isSnakeCase(text, max: 30), "\(event.name).\(key) = \(text)")
                } else {
                    #expect(value is Int, "\(event.name).\(key)")
                }
            }
        }
        #expect(AnalyticsEvent.jobSearch(queryLength: 6).parameters == ["query_length": 6])
        #expect(AnalyticsEvent.signInCompleted(provider: .init("email")).parameters == ["provider": "other"])
    }

    @Test func errorKindsComeFromTheErrorNotItsMessage() {
        #expect(ErrorKind(URLError(.notConnectedToInternet)) == .offline)
        #expect(ErrorKind(JobAPIError.timedOut) == .timeout)
        #expect(ErrorKind(JobAPIError.server("Anything the server said")) == .server)
        #expect(ErrorKind(ResumeSaveError.versionLimit) == .limit)
        #expect(ErrorKind(CocoaError(.fileReadCorruptFile)) == .unknown)
    }

    /// Tests run without Firebase: logging and the user id are no-ops.
    @Test func withoutFirebaseEverythingIsANoOp() {
        Telemetry.configure()
        #expect(!Telemetry.isEnabled)
        Telemetry.log(.appOpened)
        Telemetry.setUser(UUID())
        Telemetry.setUser(nil)
    }
}

// MARK: - Theme

@MainActor
struct ThemeStoreTests {

    private func defaults() -> UserDefaults {
        let name = "theme-tests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func guestsStartInLightEveryLaunch() {
        let defaults = defaults()
        let first = ThemeStore(defaults: defaults)
        first.sessionChanged(to: .welcome)
        #expect(first.appearance == .light)
        first.toggle()
        first.sessionChanged(to: .guest) // Welcome → guest keeps the choice
        #expect(first.appearance == .dark)

        let relaunch = ThemeStore(defaults: defaults)
        relaunch.sessionChanged(to: .welcome)
        #expect(relaunch.appearance == .light)
    }

    @Test func signedInChoiceIsRestoredOnLaunch() {
        let defaults = defaults()
        let first = ThemeStore(defaults: defaults)
        first.sessionChanged(to: .signedIn)
        first.toggle()
        #expect(first.appearance == .dark)

        // Dark from the start (no light flash while the session is read)
        let relaunch = ThemeStore(defaults: defaults)
        #expect(relaunch.appearance == .dark)
        relaunch.sessionChanged(to: .signedIn)
        #expect(relaunch.appearance == .dark)

        // Signing out goes back to Light and forgets the choice
        relaunch.sessionChanged(to: .welcome)
        #expect(relaunch.appearance == .light)
        #expect(ThemeStore(defaults: defaults).appearance == .light)
    }

    @Test func guestChoiceCarriesIntoSignIn() {
        let defaults = defaults()
        let store = ThemeStore(defaults: defaults)
        store.sessionChanged(to: .welcome)
        store.toggle()
        store.sessionChanged(to: .signedIn)
        #expect(store.appearance == .dark)
        #expect(ThemeStore(defaults: defaults).appearance == .dark)
    }
}

// MARK: - Backend Wake-up

@MainActor
struct BackendStatusTests {

    /// A slow first request shows "Getting things ready…"; once the server
    /// answers, it's awake and fast or slow requests no longer show it.
    @Test func slowFirstRequestMeansWakingUntilTheServerAnswers() async throws {
        let status = BackendStatus()
        #expect(!status.isWaking)

        status.requestStarted()
        #expect(!status.isWaking) // not straight away
        try await Task.sleep(for: .seconds(3.5))
        #expect(status.isWaking)

        status.requestFinished(HTTPURLResponse())
        #expect(!status.isWaking)

        // Answered recently: a slow request is just slow
        status.requestStarted()
        try await Task.sleep(for: .seconds(3.5))
        #expect(!status.isWaking)
        status.requestFinished(nil)
    }
}

import SwiftUI
private typealias EmptyLabel = EmptyView
