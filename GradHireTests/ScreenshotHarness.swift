//
//  ScreenshotHarness.swift
//  GradHireTests
//
//  Renders real screens with sample data in light and dark, for design
//  review. Off unless SCREENSHOT_DIR is set (pass it to xcodebuild as
//  TEST_RUNNER_SCREENSHOT_DIR). Optional: SCREENSHOT_WIDTH (points, default
//  402 = iPhone 17 Pro; 375 = iPhone SE, 440 = Pro Max) and SCREENSHOT_TYPE
//  (a DynamicTypeSize name such as "large" or "accessibility3").
//
//  The Optimize screen calls the real backend with a sample resume (as a
//  guest), so its content is genuine.
//

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import GradHire

// MARK: - Harness

@MainActor
private enum Snapshot {

    static let environment = ProcessInfo.processInfo.environment
    static let directory = environment["SCREENSHOT_DIR"]
    static let width = CGFloat(Double(environment["SCREENSHOT_WIDTH"] ?? "") ?? 402)
    static let typeName = environment["SCREENSHOT_TYPE"] ?? "large"

    static var typeSize: DynamicTypeSize {
        DynamicTypeSize.allCases.first { "\($0)" == typeName } ?? .large
    }

    /// Shows `view` in its own window, waits, then saves it once per theme.
    static func capture<V: View>(_ name: String, height: CGFloat = 2400, settle: Duration = .seconds(2), _ view: V) async throws {
        let directory = try #require(directory)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)

        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: height)
        window.rootViewController = UIHostingController(rootView: view.environment(\.dynamicTypeSize, typeSize))
        window.overrideUserInterfaceStyle = .light
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        try await Task.sleep(for: settle)

        for style in [UIUserInterfaceStyle.light, .dark] {
            window.overrideUserInterfaceStyle = style
            try await Task.sleep(for: .seconds(1))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let theme = style == .dark ? "dark" : "light"
            let url = URL(fileURLWithPath: directory)
                .appendingPathComponent("\(name)-\(theme)-\(Int(width))-\(typeName).png")
            try image.pngData()?.write(to: url)
        }
    }
}

// MARK: - Sample Account

private let sampleUser = AuthUser(id: UUID(), email: nil, name: "Aarav Sharma", provider: "apple")
private let resumeId = UUID()

private func daysAgo(_ days: Double) -> Date { Date().addingTimeInterval(-days * 86_400) }

private func sampleJob(
    _ title: String, _ company: String, _ location: String, score: Int?, posted: Double,
    missing: [String] = [], minYears: Double? = nil, batches: [Int]? = nil
) -> Job {
    Job(
        id: UUID(), title: title, company: company, location: location,
        description: "Build and ship features with the team.", matchScore: score,
        applyURL: "https://www.adzuna.in/details/1", postedAt: daysAgo(posted), contractTime: "full_time",
        matchedSkills: ["Swift", "Git"], missingSkills: missing, minYears: minYears, batches: batches
    )
}

private let sampleJobs: [Job] = [
    sampleJob("iOS Developer – Fresher", "Finlytics", "Bengaluru, Karnataka", score: 91, posted: 1,
              missing: ["SwiftUI", "Combine"], batches: [2025, 2026]),
    sampleJob("Associate Software Engineer", "Thoughtwave Labs", "Pune, Maharashtra", score: 78, posted: 2,
              missing: ["Docker", "REST APIs"], minYears: 0),
    sampleJob("Graduate Engineer Trainee – Mobile", "Nexora Systems", "Hyderabad, Telangana", score: 72, posted: 3,
              missing: ["Kotlin", "SwiftUI"]),
    sampleJob("Junior Backend Developer (Python)", "Kitebyte", "Remote", score: 58, posted: 5,
              missing: ["Django", "PostgreSQL", "Docker"], minYears: 0),
    sampleJob("Software Engineer Intern", "Brightpath Health", "Chennai, Tamil Nadu", score: 66, posted: 6,
              missing: ["React", "TypeScript"]),
]

private struct SampleAuth: AuthRepository {
    var signedOut = false
    var isConfigured: Bool { true }
    func currentUser() -> AuthUser? { signedOut ? nil : sampleUser }
    func authChanges() -> AsyncStream<AuthUser?> { AsyncStream { if signedOut { $0.yield(nil) } } }
    func signInWithApple(idToken: String, nonce: String) async throws -> AuthUser { sampleUser }
    func signInWithGoogle(idToken: String, accessToken: String) async throws -> AuthUser { sampleUser }
    func updateName(_ name: String) async throws {}
    func signOut() async {}
    func signOutLocally() async {}
    func checkStoredSession() async -> StoredSessionCheck { .valid }
    func deleteAccount(appleAuthorizationCode: String?) async throws {}
}

private struct SampleApplications: ApplicationRepository {

    static let records: [ApplicationRecord] = {
        let plan: [(Int, ApplicationStatus, Double?)] = [
            (0, .applied, 9), (1, .interviewing, 12), (2, .saved, nil), (3, .applied, 2), (4, .rejected, 20),
        ]
        return plan.map { index, status, appliedDaysAgo in
            let job = sampleJobs[index]
            return ApplicationRecord(
                id: UUID(), userId: sampleUser.id, jobId: job.id, status: status, resumeId: nil, notes: nil,
                savedAt: daysAgo(25), appliedAt: appliedDaysAgo.map(daysAgo), updatedAt: daysAgo(1), followUpAt: nil,
                jobSnapshot: JobSnapshot(title: job.title, company: job.company, location: job.location,
                                         applyURL: job.applyURL, postedAt: job.postedAt, contractTime: nil,
                                         matchScore: job.matchScore, description: job.description),
                isBookmarked: true
            )
        }
    }()

    func fetchApplications() async throws -> [ApplicationRecord] { Self.records }
    func createApplication(_ application: NewApplication) async throws -> ApplicationRecord { throw URLError(.notConnectedToInternet) }
    func updateApplication(id: UUID, changes: ApplicationChanges) async throws -> ApplicationRecord { throw URLError(.notConnectedToInternet) }
    func deleteApplication(id: UUID) async throws {}
    func upsertApplication(_ application: ApplicationUpsert) async throws -> ApplicationRecord { throw URLError(.notConnectedToInternet) }
    func deleteApplication(userId: UUID, jobId: UUID) async throws {}
    func ensureJob(id: UUID, snapshot: JobSnapshot) async throws {}
    func fetchEvents(applicationId: UUID) async throws -> [ApplicationEventRecord] { [] }
}

private struct SampleResumes: ResumeRepository {

    static let list: [SavedResumeRecord] = [
        SavedResumeRecord(id: resumeId, kind: .original, parentResumeId: nil, title: "Aarav Sharma – Resume",
                          filePath: "user/resume.pdf", readinessScore: 73, createdAt: daysAgo(14)),
        SavedResumeRecord(id: UUID(), kind: .tailored, parentResumeId: resumeId, title: "iOS Developer – Finlytics",
                          filePath: "user/v1.pdf", readinessScore: 84, createdAt: daysAgo(3)),
    ]

    func fetchResumes() async throws -> [ResumeRecord] { [] }
    func fetchResumeList() async throws -> [SavedResumeRecord] { Self.list }
    func fetchResumeText(id: UUID) async throws -> String? { sampleResumeText }
    func createResume(_ resume: NewResume) async throws -> ResumeRecord { throw URLError(.notConnectedToInternet) }
    func renameResume(id: UUID, title: String) async throws {}
    func deleteResume(id: UUID) async throws {}
    func fetchActiveResumeId(userId: UUID) async throws -> UUID? { resumeId }
    func setActiveResumeId(_ id: UUID?, userId: UUID) async throws {}
    func fetchLimits() async throws -> ResumeLimits { .standard }
    func uploadResumeFile(_ data: Data, fileName: String) async throws -> String { "" }
    func signedURL(forPath path: String, expiresIn seconds: Int) async throws -> URL { URL(string: "https://example.com")! }
    func downloadResumeFile(atPath path: String) async throws -> Data { Data() }
    func deleteResumeFile(atPath path: String) async throws {}
    func fetchMatches(resumeId: UUID) async throws -> [JobMatchRecord] { [] }
    func fetchStoredMatches(resumeId: UUID) async throws -> [StoredMatchRecord] { [] }
}

private struct SampleDashboard: DashboardRepository {
    func fetchWeeklyGoal(userId: UUID) async throws -> Int? { 5 }
    func updateWeeklyGoal(_ goal: Int?, userId: UUID) async throws {}
    func fetchResumeSummaries() async throws -> [ResumeSummaryRecord] { [] }
    func fetchMatches(resumeId: UUID) async throws -> [DashboardMatchRecord] { [] }

    func fetchRecentEvents(limit: Int) async throws -> [ActivityEventRecord] {
        let records = SampleApplications.records
        let json = """
        [
          {"id": "\(UUID())", "from_status": "applied", "to_status": "interviewing", "changed_at": "\(iso(daysAgo(1)))",
           "applications": {"job_id": "\(records[1].jobId)", "job_snapshot": {"title": "\(records[1].jobSnapshot.title)", "company": "\(records[1].jobSnapshot.company)"}}},
          {"id": "\(UUID())", "from_status": "saved", "to_status": "applied", "changed_at": "\(iso(daysAgo(2)))",
           "applications": {"job_id": "\(records[3].jobId)", "job_snapshot": {"title": "\(records[3].jobSnapshot.title)", "company": "\(records[3].jobSnapshot.company)"}}},
          {"id": "\(UUID())", "from_status": null, "to_status": "saved", "changed_at": "\(iso(daysAgo(4)))",
           "applications": {"job_id": "\(records[2].jobId)", "job_snapshot": {"title": "\(records[2].jobSnapshot.title)", "company": "\(records[2].jobSnapshot.company)"}}}
        ]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([ActivityEventRecord].self, from: Data(json.utf8))
    }

    private func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
}

private let sampleResumeText = """
Aarav Sharma
Pune, India | aarav.sharma@example.com | github.com/aarav-dev

EDUCATION
B.Tech in Computer Science, Vishwakarma Institute of Technology, Pune — 2025, CGPA 8.4

PROJECTS
Expense Tracker iOS App (Swift, UIKit, Core Data)
- Built an iOS app to log daily expenses with category charts and monthly budgets
- Stored data offline with Core Data and synced backups to iCloud
Campus Events Board (Python, Flask, SQLite)
- Made a web app where student clubs post events; used by 300+ students
- Wrote REST endpoints and basic tests for the event API

EXPERIENCE
Mobile Development Intern, Pixelcraft Studios, Pune — Jan 2025 to Apr 2025
- Fixed UI bugs in a Swift app and added a settings screen
- Worked with designers to match Figma layouts on different iPhone sizes

SKILLS
Swift, UIKit, Python, Flask, SQL, Git, Xcode, Figma
"""

private let optimizeJob = Job(
    id: UUID(), title: "iOS Developer – Fresher", company: "Finlytics", location: "Bengaluru, Karnataka",
    description: """
    We are hiring a fresher iOS Developer (0–1 years). You will build features in Swift and SwiftUI, \
    integrate REST APIs, write unit tests with XCTest, and use Git in an agile team. Knowledge of \
    Combine, Core Data and App Store release basics is a plus. B.Tech/B.E. 2024 or 2025 graduates.
    """,
    matchScore: 91, applyURL: "https://www.adzuna.in/details/1", postedAt: daysAgo(1), contractTime: "full_time"
)

// MARK: - Screens

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] != nil))
struct ScreenshotHarness {

    /// The app's shared objects for the sample signed-in account.
    @MainActor
    private struct App {
        let auth: AuthViewModel
        let tracker = TrackerStore(repository: SampleApplications())
        let dashboard = DashboardViewModel(repository: SampleDashboard())
        let resumeManager = ResumeManager(resumes: SampleResumes(), applications: SampleApplications())
        let matchedJobs = MatchedJobsViewModel()
        let allJobs = AllJobsViewModel()
        let search = JobSearchViewModel()
        let router = AppRouter()
        let session: AppSession

        init(signedOut: Bool = false) {
            auth = AuthViewModel(auth: SampleAuth(signedOut: signedOut))
            if signedOut { auth.start() } // reports "signed out"
            session = AppSession(auth: auth, tracker: tracker, dashboard: dashboard, resumeManager: resumeManager,
                                 matchedJobs: matchedJobs, search: search, router: router)
        }

        func signIn() async {
            tracker.authChanged(auth.state)
            dashboard.authChanged(auth.state)
            _ = resumeManager.signedIn(userId: sampleUser.id)
            await resumeManager.reloadAccount()
            await tracker.sync()
            await dashboard.refresh(accountResumeId: resumeId)
            matchedJobs.loadAccount(resumeId: resumeId, country: "in", cached: sampleJobs)
        }

        func wrap<V: View>(_ view: V) -> some View {
            NavigationStack { view }
                .environmentObject(auth)
                .environmentObject(tracker)
                .environmentObject(dashboard)
                .environmentObject(resumeManager)
                .environmentObject(matchedJobs)
                .environmentObject(allJobs)
                .environmentObject(search)
                .environmentObject(router)
                .environmentObject(session)
                .environmentObject(SupabaseManager())
        }
    }

    @Test func home() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("home", height: 2600, app.wrap(HomeView()))
    }

    @Test func forYou() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("for-you", height: 1500, app.wrap(JobListView(country: "in", selectedTab: .constant(.forYou))))
    }

    @Test func allJobs() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("all-jobs", height: 1500, settle: .seconds(12),
                                   app.wrap(JobListView(country: "in", selectedTab: .constant(.allJobs))))
    }

    @Test func jobDetail() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("job-detail", height: 1500, app.wrap(JobDetailView(job: sampleJobs[0])))
    }

    @Test func tracker() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("tracker", height: 1700, app.wrap(TrackerView()))
    }

    @Test func trackerDetail() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("tracker-detail", height: 1700, app.wrap(TrackerDetailView(jobId: sampleJobs[1].id)))
    }

    @Test func upload() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("upload", height: 1100, app.wrap(UploadResumeView()))
    }

    @Test func savedResumes() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("saved-resumes", height: 1000, app.wrap(SavedResumesListView()))
    }

    @Test func account() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("account", height: 1100, app.wrap(AccountView()))
    }

    @Test func signInSheet() async throws {
        let app = App(signedOut: true)
        try await Snapshot.capture("sign-in", height: 1100, app.wrap(AccountView(reason: "Sign in to save your progress", detail: "Save this job and track it from Saved to Offer.")))
    }

    @Test func welcome() async throws {
        let app = App(signedOut: true)
        try await Snapshot.capture("welcome", height: 1000, app.wrap(WelcomeView()))
    }

    @Test func resumeLimit() async throws {
        let app = App()
        await app.signIn()
        try await Snapshot.capture("resume-limit", height: 500, app.wrap(ResumeLimitSheet(prompt: .originals)))
    }

    @Test func requirementsMissing() async throws {
        let app = App()
        let card = ScrollView {
            RequirementsMissingCard(
                job: optimizeJob,
                message: "This job's summary doesn't list its requirements, so there's nothing specific to tailor your resume to.",
                onPaste: {}
            )
            .padding(16)
        }
        .background(AppBackground())
        try await Snapshot.capture("requirements-missing", height: 900, app.wrap(card))
    }

    @Test func briefListingNote() async throws {
        let app = App()
        let note = ScrollView {
            BriefListingNote(job: optimizeJob, onAdd: {})
                .padding(16)
        }
        .background(AppBackground())
        try await Snapshot.capture("brief-listing", height: 500, app.wrap(note))
    }

    @Test func pasteRequirements() async throws {
        let app = App()
        try await Snapshot.capture("paste-requirements", height: 900, app.wrap(PasteRequirementsSheet { _ in }))
    }

    // MARK: Premium

    /// Replaces the shared store with one for a sample plan (no App Store,
    /// no backend), signed in as the sample user.
    @discardableResult
    private func usePlan(_ plan: String, used: Int = 3, grace: Bool = false, trial: Bool = true) async -> SubscriptionStore {
        let store = SubscriptionStore(client: SamplePurchases(trial: trial), service: SamplePlans(plan: plan, used: used, grace: grace),
                                      defaults: UserDefaults(suiteName: "ScreenshotHarness.\(UUID().uuidString)")!)
        store.accessToken = { "token" }
        SubscriptionStore.shared = store
        await store.signedIn(sampleUser.id)
        return store
    }

    @Test func paywall() async throws {
        let app = App()
        await usePlan("free", used: 5)
        try await Snapshot.capture("paywall", height: 1300, app.wrap(PaywallView(feature: .optimizations)))
    }

    /// One screen tall (iPhone 17 Pro: 874 pt): Restore, Terms and Privacy
    /// must show without scrolling.
    @Test func paywallOneScreen() async throws {
        let app = App()
        await usePlan("free", used: 5)
        let height = CGFloat(Double(Snapshot.environment["SCREENSHOT_HEIGHT"] ?? "") ?? 874)
        try await Snapshot.capture("paywall-screen", height: height, app.wrap(PaywallView(feature: .optimizations)))
    }

    @Test func paywallNoTrial() async throws {
        let app = App()
        await usePlan("free", trial: false)
        try await Snapshot.capture("paywall-no-trial", height: 1300, app.wrap(PaywallView(feature: .skillsChecklist)))
    }

    @Test func homeFree() async throws {
        let app = App()
        await app.signIn()
        await usePlan("free", used: 2)
        try await Snapshot.capture("home-free", height: 2600, app.wrap(HomeView()))
    }

    @Test func homeGrace() async throws {
        let app = App()
        await app.signIn()
        await usePlan("premium", used: 1, grace: true)
        try await Snapshot.capture("home-grace", height: 1200, app.wrap(HomeView()))
    }

    @Test func accountFree() async throws {
        let app = App()
        await app.signIn()
        await usePlan("free", used: 4)
        try await Snapshot.capture("account-free", height: 1200, app.wrap(AccountView()))
    }

    @Test func accountPremium() async throws {
        let app = App()
        await app.signIn()
        let store = await usePlan("premium")
        await store.purchase(PlanOption(id: "m", productId: "m", kind: .monthly, title: "Monthly", priceText: "₹199",
                                        price: 199, months: 1, perMonthText: nil, trialText: nil, periodText: "month"))
        try await Snapshot.capture("account-premium", height: 1200, app.wrap(AccountView()))
    }

    @Test func jobDetailFree() async throws {
        let app = App()
        await app.signIn()
        await usePlan("free", used: 2)
        try await Snapshot.capture("job-detail-free", height: 1500, app.wrap(JobDetailView(job: sampleJobs[0])))
    }

    /// The Optimize screen's Premium pieces: locked checklist and the limit card.
    @Test func optimizeLocks() async throws {
        let app = App()
        let store = await usePlan("free", used: 5)
        let skills = [
            MissingSkill(name: "Docker", required: true, quote: ""),
            MissingSkill(name: "REST APIs", required: true, quote: ""),
            MissingSkill(name: "Unit Testing", required: false, quote: ""),
            MissingSkill(name: "CI/CD", required: false, quote: ""),
        ]
        let screen = ScrollView {
            VStack(spacing: 14) {
                OptimizeLimitCard(icon: "sparkles", title: "You're out of free optimizations",
                                  message: store.message(for: .optimizations) + ".", buttonTitle: "Upgrade to Premium") {}
                SkillsChecklistCard(skills: skills, isWorking: false, errorMessage: nil) { _ in }
                ResumePreviewCard(state: .failed("Preview"), editLocked: true, onOpen: {}, onEdit: {}, onRetry: {})
                OptimizeLimitCard(icon: "person.crop.circle.badge.plus", title: "Sign in to continue",
                                  message: "Guests get 1 optimization a month. Sign in for 5 free optimizations every month.",
                                  buttonTitle: "Sign in to continue") {}
            }
            .padding(16)
        }
        .background(AppBackground())
        try await Snapshot.capture("optimize-locks", height: 1700, app.wrap(screen))
    }

    /// Real backend (as a guest): analysis, rewrite and the PDF.
    @Test func optimize() async throws {
        await APIService.shared.warmUpServer()
        let app = App()
        app.resumeManager.replace(pdfData: Data(), text: sampleResumeText, fileName: "Aarav_Sharma.pdf")
        try await Snapshot.capture("optimize", height: 2400, settle: .seconds(75), app.wrap(OptimizeResumeView(job: optimizeJob)))
    }
}

// MARK: - Sample Plans (no App Store, no backend)

private final class SamplePurchases: PurchasesClient {
    let trial: Bool
    var state = StoreState.none
    init(trial: Bool) { self.trial = trial }

    let isConfigured = true
    func logIn(_ userId: String) async throws -> StoreState { state }
    func logOut() async {}
    func currentState() async throws -> StoreState { state }
    func plans() async throws -> [PlanOption] {
        [
            PlanOption(id: "monthly", productId: "gradhire_premium_monthly", kind: .monthly, title: "Monthly",
                       priceText: "₹199.00", price: 199, months: 1, perMonthText: nil,
                       trialText: trial ? "1-week free trial" : nil, periodText: "month"),
            PlanOption(id: "three_month", productId: "gradhire_premium_3m", kind: .threeMonth, title: "3 months",
                       priceText: "₹449.00", price: 449, months: 3, perMonthText: "₹149.67/mo",
                       trialText: trial ? "1-week free trial" : nil, periodText: "3 months"),
        ]
    }
    func purchase(_ plan: PlanOption) async throws -> PurchaseResult {
        state = StoreState(premium: true, expiresAt: Date().addingTimeInterval(30 * 86_400), willRenew: true,
                           productId: plan.productId, isTrial: false)
        return .purchased(state)
    }
    func restore() async throws -> StoreState { state }
    func stateUpdates() -> AsyncStream<StoreState> { AsyncStream { $0.finish() } }
}

private final class SamplePlans: PlanService {
    let plan: String
    let used: Int
    let grace: Bool
    init(plan: String, used: Int, grace: Bool) { self.plan = plan; self.used = used; self.grace = grace }

    func planStatus(accessToken: String?) async throws -> PlanStatus {
        let limit = plan == "premium" ? 100 : 5
        return PlanStatus(
            plan: plan,
            subscription: .init(active: false, productId: nil, expiresAt: nil, willRenew: nil, periodType: nil),
            grace: .init(active: grace, endsAt: grace ? Date().addingTimeInterval(6 * 86_400) : nil,
                         startedNow: false, showNotice: grace),
            usage: .init(optimizationsUsed: used, optimizationsLimit: limit, unlimited: plan == "premium",
                         remaining: max(limit - used, 0), resetsAt: Date().addingTimeInterval(12 * 86_400)),
            limits: [
                "free": .init(maxOriginals: 2, maxVersions: 6, optimizations: 5, unlimited: false),
                "premium": .init(maxOriginals: 4, maxVersions: 10, optimizations: 100, unlimited: true),
                "guest": .init(maxOriginals: 0, maxVersions: 0, optimizations: 1, unlimited: false),
            ],
            guestOptimizationsPerSession: 1
        )
    }
    func syncSubscription(accessToken: String) async throws -> PlanStatus {
        let status = try await planStatus(accessToken: accessToken)
        return PlanStatus(plan: "premium",
                          subscription: .init(active: true, productId: "gradhire_premium_monthly",
                                              expiresAt: Date().addingTimeInterval(30 * 86_400), willRenew: true, periodType: "normal"),
                          grace: status.grace, usage: status.usage, limits: status.limits,
                          guestOptimizationsPerSession: 1)
    }
    func graceNoticeSeen(accessToken: String) async throws {}
}
