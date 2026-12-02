import Foundation
import Combine
import RevenueCat

// MARK: - Plan Status (backend)

/// GET /subscription/status: the user's plan, every plan's limits and this
/// month's usage. The limits live in one table on the backend, so the app
/// never hardcodes a number.
struct PlanStatus: Codable, Equatable {

    struct Limits: Codable, Equatable {
        let maxOriginals: Int
        let maxVersions: Int
        let optimizations: Int
        /// Shown as "Unlimited" (the number is only a fair-use cap)
        let unlimited: Bool
    }

    struct Subscription: Codable, Equatable {
        let active: Bool
        let productId: String?
        let expiresAt: Date?
        let willRenew: Bool?
        let periodType: String?
    }

    struct Grace: Codable, Equatable {
        let active: Bool
        let endsAt: Date?
        let startedNow: Bool
        let showNotice: Bool
    }

    struct Usage: Codable, Equatable {
        let optimizationsUsed: Int
        let optimizationsLimit: Int
        let unlimited: Bool
        let remaining: Int
        let resetsAt: Date
    }

    /// "free", "premium" or "guest"
    let plan: String
    let subscription: Subscription?
    let grace: Grace?
    let usage: Usage?
    let limits: [String: Limits]
    let guestOptimizationsPerSession: Int

    var isPremium: Bool { plan == "premium" }
}

/// Premium: the skills most often missing across the active resume's matches.
struct SkillGapInsights: Decodable, Equatable {
    struct Gap: Decodable, Equatable, Identifiable {
        let skill: String
        let count: Int
        var id: String { skill }
    }
    let matches: Int
    let gaps: [Gap]
}

/// The backend refused because of the user's plan: X-Error-Code
/// limit_reached (429) or premium_required (403/401).
struct PlanLimitError: LocalizedError, Equatable {

    enum Code: String { case limitReached = "limit_reached", premiumRequired = "premium_required" }
    enum Limit: String { case optimizations, fairUse = "fair_use" }

    let code: Code
    let message: String
    let limit: Limit?
    /// premium_required: which feature (e.g. "edit_included")
    let feature: String?
    let resetsAt: Date?

    var errorDescription: String? { message }

    init(code: Code, message: String, limit: Limit? = nil, feature: String? = nil, resetsAt: Date? = nil) {
        self.code = code
        self.message = message
        self.limit = limit
        self.feature = feature
        self.resetsAt = resetsAt
    }

    init?(response: HTTPURLResponse, data: Data) {
        guard let raw = response.value(forHTTPHeaderField: "X-Error-Code"), let code = Code(rawValue: raw) else { return nil }
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        self.code = code
        message = json["detail"] as? String ?? (code == .limitReached
            ? "You've reached this month's limit."
            : "This is a Premium feature.")
        limit = (json["limit"] as? String).flatMap(Limit.init(rawValue:))
        feature = json["feature"] as? String
        resetsAt = (json["resets_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
    }
}

// MARK: - Premium Features

/// What opened the paywall. Each locked feature has its own message.
enum PremiumFeature: String, Identifiable {
    case optimizations
    case skillsChecklist = "skills_checklist"
    case editIncluded = "edit_included"
    case skillGaps = "skill_gaps"
    case savedResumes = "saved_resumes"
    /// The dashboard's "Upgrade to Premium" card
    case dashboard
    case account
    case graceNotice = "grace_notice"

    var id: String { rawValue }
}

/// Which plan was bought (analytics only)
enum PlanKind: String {
    case monthly, threeMonth = "three_month", other
}

// MARK: - Store (RevenueCat behind a protocol, so tests can fake it)

/// One plan on the paywall, with StoreKit's own localized prices.
struct PlanOption: Identifiable, Equatable {
    let id: String
    let productId: String
    let kind: PlanKind
    /// "Monthly", "3 months"
    let title: String
    let priceText: String
    let price: Decimal
    /// The billing period in months (1, 3, 12; 0 when unknown)
    let months: Int
    /// "₹149/mo" for longer plans
    let perMonthText: String?
    /// "1-week free trial", only when this Apple ID is eligible
    let trialText: String?
    /// "month", "3 months": for "then ₹449 every 3 months"
    let periodText: String
}

/// What the App Store / RevenueCat says about this user.
struct StoreState: Equatable {
    var premium: Bool
    var expiresAt: Date?
    var willRenew: Bool
    var productId: String?
    var isTrial: Bool

    static let none = StoreState(premium: false, expiresAt: nil, willRenew: false, productId: nil, isTrial: false)
}

enum PurchaseResult: Equatable {
    case purchased(StoreState)
    case cancelled
    /// Ask to Buy or Strong Customer Authentication: finishes later
    case pending
}

enum StoreError: LocalizedError, Equatable {
    case notConfigured
    case notAllowed
    case network
    case alreadySubscribed
    case other(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Subscriptions aren't available right now. Please try again later."
        case .notAllowed: return "Purchases aren't allowed on this device (check Screen Time restrictions)."
        case .network: return "You're offline. Check your connection and try again."
        case .alreadySubscribed: return "This Apple ID already has Premium. Tap Restore Purchases to use it here."
        case .other(let message): return message
        }
    }
}

protocol PurchasesClient: AnyObject {
    var isConfigured: Bool { get }
    func logIn(_ userId: String) async throws -> StoreState
    func logOut() async
    /// Read from RevenueCat now, not from its cache (which can still show an
    /// ended subscription for a few minutes)
    func currentState() async throws -> StoreState
    func plans() async throws -> [PlanOption]
    func purchase(_ plan: PlanOption) async throws -> PurchaseResult
    func restore() async throws -> StoreState
    /// New states as RevenueCat learns of them (renewals, expiry, purchases
    /// finished outside the app)
    func stateUpdates() -> AsyncStream<StoreState>
}

/// The real store: RevenueCat. The app user id is the Supabase user id.
final class RevenueCatClient: PurchasesClient {

    static let entitlementId = "premium"

    private(set) var isConfigured = false
    private var packages: [String: Package] = [:]

    /// Configures RevenueCat with the public SDK key from Info.plist (set in
    /// Secrets.xcconfig). Without a key, purchases are off.
    init(bundle: Bundle = .main) {
        let key = (bundle.object(forInfoDictionaryKey: "REVENUECAT_API_KEY") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        guard key.hasPrefix("appl_"),
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        #if DEBUG
        Purchases.logLevel = .warn
        #else
        Purchases.logLevel = .error
        #endif
        Purchases.configure(with: Configuration.Builder(withAPIKey: key).build())
        isConfigured = true
    }

    func logIn(_ userId: String) async throws -> StoreState {
        guard isConfigured else { throw StoreError.notConfigured }
        let (info, _) = try await Purchases.shared.logIn(userId)
        return Self.state(info)
    }

    func logOut() async {
        guard isConfigured, !Purchases.shared.isAnonymous else { return }
        _ = try? await Purchases.shared.logOut()
    }

    func currentState() async throws -> StoreState {
        guard isConfigured else { throw StoreError.notConfigured }
        return Self.state(try await Purchases.shared.customerInfo(fetchPolicy: .fetchCurrent))
    }

    func plans() async throws -> [PlanOption] {
        guard isConfigured else { throw StoreError.notConfigured }
        let offering: Offering?
        do {
            offering = try await Purchases.shared.offerings().current
        } catch {
            throw Self.storeError(error)
        }
        let available = offering?.availablePackages ?? []
        let eligibility = await Purchases.shared.checkTrialOrIntroDiscountEligibility(packages: available)
        packages = Dictionary(available.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
        return available.map { package in
            Self.option(package, trialEligible: eligibility[package]?.status == .eligible)
        }
        .sorted { $0.months < $1.months }
    }

    func purchase(_ plan: PlanOption) async throws -> PurchaseResult {
        guard isConfigured else { throw StoreError.notConfigured }
        guard let package = packages[plan.id] else { throw StoreError.other("This plan isn't available right now. Please try again.") }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled { return .cancelled }
            return .purchased(Self.state(result.customerInfo))
        } catch let error as ErrorCode {
            switch error {
            case .purchaseCancelledError: return .cancelled
            case .paymentPendingError: return .pending
            default: throw Self.storeError(error)
            }
        } catch {
            throw Self.storeError(error)
        }
    }

    func restore() async throws -> StoreState {
        guard isConfigured else { throw StoreError.notConfigured }
        do {
            return Self.state(try await Purchases.shared.restorePurchases())
        } catch {
            throw Self.storeError(error)
        }
    }

    func stateUpdates() -> AsyncStream<StoreState> {
        guard isConfigured else { return AsyncStream { $0.finish() } }
        return AsyncStream { continuation in
            let task = Task {
                for await info in Purchases.shared.customerInfoStream {
                    continuation.yield(Self.state(info))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Mapping

    private static func state(_ info: CustomerInfo) -> StoreState {
        guard let entitlement = info.entitlements[entitlementId], entitlement.isActive else { return .none }
        return StoreState(
            premium: true,
            expiresAt: entitlement.expirationDate,
            willRenew: entitlement.willRenew,
            productId: entitlement.productIdentifier,
            isTrial: entitlement.periodType == .trial
        )
    }

    private static func option(_ package: Package, trialEligible: Bool) -> PlanOption {
        let product = package.storeProduct
        let months = Self.months(product.subscriptionPeriod)
        let kind: PlanKind
        switch package.packageType {
        case .monthly: kind = .monthly
        case .threeMonth: kind = .threeMonth
        default: kind = months == 1 ? .monthly : (months == 3 ? .threeMonth : .other)
        }

        var trial: String?
        if trialEligible, let intro = product.introductoryDiscount, intro.paymentMode == .freeTrial {
            trial = "\(Self.periodText(intro.subscriptionPeriod, hyphenated: true)) free trial"
        }

        return PlanOption(
            id: package.identifier,
            productId: product.productIdentifier,
            kind: kind,
            title: months == 1 ? "Monthly" : (months > 1 ? "\(months) months" : product.localizedTitle),
            priceText: product.localizedPriceString,
            price: product.price,
            months: months,
            perMonthText: months > 1 ? product.localizedPricePerMonth.map { "\($0)/mo" } : nil,
            trialText: trial,
            periodText: product.subscriptionPeriod.map { Self.periodText($0, hyphenated: false) } ?? "period"
        )
    }

    private static func months(_ period: SubscriptionPeriod?) -> Int {
        guard let period else { return 0 }
        switch period.unit {
        case .month: return period.value
        case .year: return period.value * 12
        default: return 0
        }
    }

    /// "1-week" (hyphenated) or "3 months"
    private static func periodText(_ period: SubscriptionPeriod, hyphenated: Bool) -> String {
        let unit: String
        switch period.unit {
        case .day: unit = "day"
        case .week: unit = "week"
        case .month: unit = "month"
        case .year: unit = "year"
        @unknown default: unit = "period"
        }
        if hyphenated { return "\(period.value)-\(unit)" }
        return period.value == 1 ? unit : "\(period.value) \(unit)s"
    }

    private static func storeError(_ error: Error) -> StoreError {
        if let code = error as? ErrorCode {
            switch code {
            case .networkError, .offlineConnectionError: return .network
            case .purchaseNotAllowedError: return .notAllowed
            case .productAlreadyPurchasedError: return .alreadySubscribed
            default: break
            }
        }
        return .other("The purchase couldn't be completed. Please try again.")
    }
}

// MARK: - Plan Service (backend), behind a protocol for tests

protocol PlanService {
    func planStatus(accessToken: String?) async throws -> PlanStatus
    func syncSubscription(accessToken: String) async throws -> PlanStatus
    func graceNoticeSeen(accessToken: String) async throws
}

extension APIService: PlanService {}

// MARK: - Subscription Store

/// Premium state for the whole app: the user's plan and usage from the
/// backend (the source of truth for limits), the App Store state from
/// RevenueCat (so a purchase unlocks at once), the plans on the paywall,
/// and which paywall is showing.
@MainActor
final class SubscriptionStore: ObservableObject {

    /// The app's one store. A var only so screenshot tests can put in a
    /// store with sample plans; the app never replaces it.
    static var shared = SubscriptionStore(client: RevenueCatClient(), service: APIService.shared)

    struct PaywallRequest: Identifiable, Equatable {
        let feature: PremiumFeature
        var id: String { feature.rawValue }
    }

    enum PlansState: Equatable { case idle, loading, loaded, failed(String) }
    enum Busy: Equatable { case purchasing(String), restoring }

    struct Alert: Identifiable, Equatable {
        let title: String
        let message: String
        /// A failed restore: offer to try again
        var offersRetry = false
        var id: String { title + message }
    }

    @Published private(set) var status: PlanStatus? {
        // Kept for the next launch, so the plan shows before the network answers
        didSet { saveStatus() }
    }
    @Published private(set) var store: StoreState = .none
    @Published private(set) var plans: [PlanOption] = []
    @Published private(set) var plansState: PlansState = .idle
    @Published var paywall: PaywallRequest?
    @Published private(set) var busy: Busy?
    @Published var alert: Alert?
    /// Guests: optimizations this month on this device (kept across launches,
    /// so reopening the app doesn't give another one)
    @Published private(set) var guestOptimizationsUsed = 0
    /// Shown once after a purchase or restore unlocks Premium
    @Published var notice: String?

    /// The signed-in user's access token (nil for guests)
    var accessToken: () async -> String? = { nil }
    /// Asks a guest to sign in; the paywall follows once they have
    var requireSignIn: (PremiumFeature) -> Void = { _ in }

    private let client: PurchasesClient
    private let service: PlanService
    private let defaults: UserDefaults
    private var userId: UUID?
    private var pendingAfterSignIn: PremiumFeature?
    private var updatesTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?

    init(client: PurchasesClient, service: PlanService, defaults: UserDefaults = .standard) {
        self.client = client
        self.service = service
        self.defaults = defaults
        guestOptimizationsUsed = loadGuestUsage()
    }

    // MARK: Derived

    var isSignedIn: Bool { userId != nil }
    /// Premium from the App Store at once, or from the server (subscription
    /// or the grace period)
    var isPremium: Bool { isSignedIn && (storePremium || status?.isPremium == true) }
    var isInGrace: Bool { status?.grace?.active == true && !storePremium && status?.subscription?.active != true }

    /// The App Store's Premium, unless its end date has already passed
    private var storePremium: Bool {
        store.premium && (store.expiresAt.map { $0 > Date() } ?? true)
    }

    /// The plan shown says Premium, but its end date has passed: it's out of date
    var planHasEnded: Bool {
        let now = Date()
        if store.premium, let ends = store.expiresAt, ends <= now { return true }
        if status?.subscription?.active == true, let ends = status?.subscription?.expiresAt, ends <= now { return true }
        if status?.grace?.active == true, let ends = status?.grace?.endsAt, ends <= now { return true }
        return false
    }
    var canPurchase: Bool { client.isConfigured }

    func limits(_ plan: String) -> PlanStatus.Limits? { status?.limits[plan] }

    /// The saved-resume limits for the user's plan (nil: not known yet)
    var resumeLimits: ResumeLimits? {
        guard isSignedIn, let limits = limits(isPremium ? "premium" : "free") else { return nil }
        return ResumeLimits(maxOriginals: limits.maxOriginals, maxVersions: limits.maxVersions)
    }

    var freeOptimizations: Int { limits("free")?.optimizations ?? 5 }
    var guestOptimizationLimit: Int { status?.guestOptimizationsPerSession ?? 1 }
    var guestHasOptimizationLeft: Bool { guestOptimizationsUsed < guestOptimizationLimit }

    /// Free users with none left this month (nil when unknown)
    var freeOptimizationsLeft: Int? {
        guard isSignedIn, !isPremium, let usage = status?.usage, !usage.unlimited else { return nil }
        return usage.remaining
    }

    var resetsAt: Date? { status?.usage?.resetsAt }

    var resetDateText: String {
        guard let resetsAt else { return "the 1st of next month" }
        return Self.dayMonth(resetsAt)
    }

    /// "3 of 5 free optimizations left this month", "Unlimited optimizations"
    var usageLine: String? {
        if !isSignedIn {
            let left = max(guestOptimizationLimit - guestOptimizationsUsed, 0)
            return left > 0
                ? "\(left) free optimization\(left == 1 ? "" : "s") as a guest. Sign in for more."
                : "Sign in to keep optimizing"
        }
        if isPremium { return "Unlimited optimizations with Premium" }
        guard let usage = status?.usage else { return nil }
        return "\(usage.remaining) of \(usage.optimizationsLimit) free optimizations left this month"
    }

    /// The renewal or end date shown in Account
    var planDateLine: String? {
        if let expires = store.expiresAt ?? status?.subscription?.expiresAt, store.premium || status?.subscription?.active == true {
            let renews = store.premium ? store.willRenew : (status?.subscription?.willRenew ?? false)
            return (renews ? "Renews on " : "Ends on ") + Self.dayMonthYear(expires)
        }
        if isInGrace, let ends = status?.grace?.endsAt {
            return "Free Premium week ends on " + Self.dayMonthYear(ends)
        }
        return nil
    }

    /// Paywall headline for each locked feature
    func message(for feature: PremiumFeature) -> String {
        switch feature {
        case .skillsChecklist:
            return "Confirm skills you have and watch your score update with Premium"
        case .editIncluded:
            return "Choose exactly what goes on your one-page resume with Premium"
        case .skillGaps:
            return "See which skills your matched jobs ask for most with Premium"
        case .optimizations:
            return "You've used your \(freeOptimizations) free optimizations this month. Upgrade for unlimited, or wait until \(resetDateText)"
        case .savedResumes:
            let premium = limits("premium")
            return "Save up to \(premium?.maxOriginals ?? 4) resumes and \(premium?.maxVersions ?? 10) tailored versions with Premium"
        case .dashboard, .account, .graceNotice:
            return "Unlimited optimizations and every tool to tailor your resume"
        }
    }

    // MARK: Lifecycle

    /// Once at launch: the guest limits, and App Store updates as they come.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            guard let stream = self?.client.stateUpdates() else { return }
            for await state in stream {
                guard let self, self.isSignedIn else { continue }
                let unlocked = state.premium && !self.store.premium
                self.store = state
                // Bought or renewed outside a paywall (e.g. Ask to Buy approved)
                if unlocked { await self.syncWithServer() }
            }
        }
        refresh()
    }

    func signedIn(_ id: UUID) async {
        guard userId != id else { return }
        userId = id
        status = cachedStatus(for: id)
        if client.isConfigured, let state = try? await client.logIn(id.uuidString.lowercased()) {
            store = state
        }
        await loadStatus()

        if let pending = pendingAfterSignIn {
            pendingAfterSignIn = nil
            // Let the sign-in sheet finish closing; a second sheet presented
            // during that animation is dropped
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !isPremium || isInGrace { paywall = PaywallRequest(feature: pending) }
        }
    }

    func signedOut() {
        let wasSignedIn = userId != nil
        userId = nil
        status = nil
        store = .none
        paywall = nil
        pendingAfterSignIn = nil
        defaults.removeObject(forKey: Self.statusKey)
        if wasSignedIn {
            Task { await client.logOut() }
        }
        refresh()
    }

    /// Launch, return to the foreground and any plan refusal from the
    /// server: plan, usage and App Store state.
    func refresh() {
        refreshTask?.cancel()
        guestOptimizationsUsed = loadGuestUsage()
        refreshTask = Task { [weak self] in await self?.reload() }
    }

    /// Before a Premium action or a new optimization: reloads only when the
    /// plan shown has already ended, so the app acts on the real plan.
    func refreshIfPlanEnded() async {
        guard planHasEnded else { return }
        await reload()
    }

    private func reload() async {
        if isSignedIn, client.isConfigured, let state = try? await client.currentState() {
            store = state
        }
        await loadStatus()
    }

    /// After an optimization: the remaining count changed.
    func refreshUsage() async {
        await loadStatus()
    }

    private func loadStatus() async {
        let token = isSignedIn ? await accessToken() : nil
        let requestedFor = userId
        guard let fresh = try? await service.planStatus(accessToken: token), requestedFor == userId else { return }
        apply(fresh)
    }

    private func apply(_ fresh: PlanStatus) {
        if fresh.grace?.startedNow == true { Telemetry.log(.gracePeriodStarted) }
        status = fresh
    }

    // MARK: Paywall

    /// A locked feature was tapped.
    func featureTapped(_ feature: PremiumFeature) {
        Telemetry.log(.premiumFeatureTapped(feature: feature))
        showPaywall(feature)
    }

    /// Guests sign in first; subscribers never see the paywall (users in
    /// the free week can, to keep Premium).
    func showPaywall(_ feature: PremiumFeature) {
        guard !isPremium || isInGrace else { return }
        guard isSignedIn else {
            pendingAfterSignIn = feature
            requireSignIn(feature)
            return
        }
        paywall = PaywallRequest(feature: feature)
    }

    /// The sign-in sheet closed without signing in.
    func signInCancelled() {
        pendingAfterSignIn = nil
    }

    func loadPlans() async {
        guard plansState != .loading else { return }
        guard client.isConfigured else {
            plansState = .failed(StoreError.notConfigured.localizedDescription)
            return
        }
        plansState = .loading
        do {
            let loaded = try await client.plans()
            plans = loaded
            plansState = loaded.isEmpty
                ? .failed("Plans aren't available right now. Please try again later.")
                : .loaded
        } catch {
            plansState = .failed((error as? LocalizedError)?.errorDescription ?? StoreError.network.localizedDescription)
        }
    }

    /// 3-month vs monthly, from the real prices: "Save 25%" (nil when
    /// there's no saving to show)
    func savingsPercent(for plan: PlanOption) -> Int? {
        guard plan.months > 1,
              let monthly = plans.first(where: { $0.months == 1 }),
              monthly.price > 0 else { return nil }
        let fullPrice = monthly.price * Decimal(plan.months)
        var saving = (fullPrice - plan.price) / fullPrice * 100
        // Rounded down, so the badge never overstates the saving
        var whole = Decimal()
        NSDecimalRound(&whole, &saving, 0, .down)
        let percent = NSDecimalNumber(decimal: whole).intValue
        return percent >= 1 ? percent : nil
    }

    /// Returns true when Premium is now unlocked.
    @discardableResult
    func purchase(_ plan: PlanOption) async -> Bool {
        guard busy == nil else { return false }
        busy = .purchasing(plan.id)
        defer { busy = nil }
        Telemetry.log(.purchaseStarted(product: plan.kind))
        do {
            switch try await client.purchase(plan) {
            case .purchased(let state):
                store = state
                Telemetry.log(.purchaseCompleted(product: plan.kind))
                await syncWithServer()
                paywall = nil
                notice = "Welcome to Premium. Everything is unlocked."
                return true
            case .cancelled:
                Telemetry.log(.purchaseCancelled)
                return false
            case .pending:
                alert = Alert(
                    title: "Waiting for approval",
                    message: "Your purchase needs approval (for example, Ask to Buy). Premium unlocks as soon as it's approved."
                )
                return false
            }
        } catch {
            Telemetry.log(.purchaseFailed)
            alert = Alert(title: "Purchase didn't go through", message: (error as? LocalizedError)?.errorDescription ?? "Please try again.")
            return false
        }
    }

    @discardableResult
    func restore() async -> Bool {
        guard busy == nil else { return false }
        busy = .restoring
        defer { busy = nil }
        do {
            let state = try await client.restore()
            store = state
            Telemetry.log(.restoreCompleted)
            await syncWithServer()
            // Confirmed where the user tapped Restore (the paywall closes
            // when this is dismissed)
            if state.premium {
                alert = Alert(title: "Purchases restored", message: "Premium is active.")
                return true
            }
            alert = Alert(title: "No subscription found", message: "No active subscription found for this Apple ID.")
            return false
        } catch {
            alert = Alert(
                title: "Couldn't restore purchases",
                message: (error as? LocalizedError)?.errorDescription ?? "Please check your connection and try again.",
                offersRetry: true
            )
            return false
        }
    }

    /// The server reads RevenueCat now, so limits lift without waiting for
    /// the webhook.
    private func syncWithServer() async {
        guard isSignedIn, let token = await accessToken() else { return }
        if let fresh = try? await service.syncSubscription(accessToken: token) {
            apply(fresh)
        } else {
            await loadStatus()
        }
    }

    // MARK: Usage

    /// A guest got a new optimization (not a reopened one).
    func recordGuestOptimization() {
        guard !isSignedIn else { return }
        guestOptimizationsUsed = loadGuestUsage() + 1
        defaults.set(["month": Self.monthKey(), "used": guestOptimizationsUsed], forKey: Self.guestKey)
    }

    /// Resets on the 1st of each month (IST), like the free plan
    private func loadGuestUsage() -> Int {
        guard let saved = defaults.dictionary(forKey: Self.guestKey),
              saved["month"] as? String == Self.monthKey() else { return 0 }
        return saved["used"] as? Int ?? 0
    }

    // MARK: Saved Plan

    private struct SavedStatus: Codable {
        let userId: UUID
        let status: PlanStatus
    }

    private static let statusKey = "subscription.planStatus"
    private static let guestKey = "subscription.guestOptimizations"

    private func cachedStatus(for id: UUID) -> PlanStatus? {
        guard let data = defaults.data(forKey: Self.statusKey),
              let saved = try? Self.cacheDecoder.decode(SavedStatus.self, from: data),
              saved.userId == id else { return nil }
        return saved.status
    }

    private func saveStatus() {
        guard let userId, let status,
              let data = try? Self.cacheEncoder.encode(SavedStatus(userId: userId, status: status)) else { return }
        defaults.set(data, forKey: Self.statusKey)
    }

    private static let cacheEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let cacheDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// The server refused an optimization. Its answer decides, not the plan
    /// shown here (which can be out of date): the free limit opens the
    /// paywall once the real plan has loaded; fair use only shows its card.
    func optimizationRefused(_ error: PlanLimitError) {
        guard error.limit == .optimizations else { return }
        let reloading = refreshTask
        Task { [weak self] in
            await reloading?.value
            self?.showPaywall(.optimizations)
        }
    }

    // MARK: Grace Notice

    var showsGraceNotice: Bool { isSignedIn && status?.grace?.showNotice == true }

    func graceNoticeSeen() {
        guard let current = status, let grace = current.grace else { return }
        status = PlanStatus(
            plan: current.plan, subscription: current.subscription,
            grace: PlanStatus.Grace(active: grace.active, endsAt: grace.endsAt, startedNow: false, showNotice: false),
            usage: current.usage, limits: current.limits,
            guestOptimizationsPerSession: current.guestOptimizationsPerSession
        )
        Task {
            guard let token = await accessToken() else { return }
            try? await service.graceNoticeSeen(accessToken: token)
        }
    }

    // MARK: Formatting

    static func dayMonth(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.wide)
        style.timeZone = ist
        return date.formatted(style)
    }

    static func dayMonthYear(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.wide).year()
        style.timeZone = ist
        return date.formatted(style)
    }

    /// "2026-12": the IST month a guest's optimization counts in
    private static func monthKey(_ date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ist
        let parts = calendar.dateComponents([.year, .month], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)"
    }

    /// Usage resets at midnight IST, so dates are shown in IST
    private static let ist = TimeZone(identifier: "Asia/Kolkata") ?? .current
}
