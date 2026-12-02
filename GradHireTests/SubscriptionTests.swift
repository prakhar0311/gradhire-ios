import Foundation
import Testing
@testable import GradHire

// MARK: - Test Doubles

/// The App Store, scripted.
private final class FakePurchases: PurchasesClient {
    var isConfigured = true
    var state = StoreState.none
    var nextPurchase: Result<PurchaseResult, StoreError> = .success(.cancelled)
    var restored = StoreState.none
    var restoreFails = false
    var plansToReturn: [PlanOption] = []
    private(set) var loggedIn: [String] = []
    private(set) var loggedOut = 0

    func logIn(_ userId: String) async throws -> StoreState { loggedIn.append(userId); return state }
    func logOut() async { loggedOut += 1 }
    func currentState() async throws -> StoreState { state }
    func plans() async throws -> [PlanOption] { plansToReturn }
    func purchase(_ plan: PlanOption) async throws -> PurchaseResult { try nextPurchase.get() }
    func restore() async throws -> StoreState {
        if restoreFails { throw StoreError.network }
        return restored
    }
    func stateUpdates() -> AsyncStream<StoreState> { AsyncStream { $0.finish() } }
}

/// The backend's plan endpoints, scripted.
private final class FakePlans: PlanService {
    var status: PlanStatus
    var afterSync: PlanStatus?
    var fails = false
    private(set) var syncs = 0
    private(set) var graceSeen = 0

    init(_ status: PlanStatus) { self.status = status }

    func planStatus(accessToken: String?) async throws -> PlanStatus {
        if fails { throw URLError(.timedOut) }
        return status
    }
    func syncSubscription(accessToken: String) async throws -> PlanStatus {
        syncs += 1
        if let afterSync { status = afterSync }
        return status
    }
    func graceNoticeSeen(accessToken: String) async throws { graceSeen += 1 }
}

private let limits: [String: PlanStatus.Limits] = [
    "free": .init(maxOriginals: 2, maxVersions: 6, optimizations: 5, unlimited: false),
    "premium": .init(maxOriginals: 4, maxVersions: 10, optimizations: 100, unlimited: true),
    "guest": .init(maxOriginals: 0, maxVersions: 0, optimizations: 1, unlimited: false),
]

private let resetsAt = ISO8601DateFormatter().date(from: "2026-12-31T18:30:00Z")!

private func status(plan: String = "free", used: Int = 2, grace: PlanStatus.Grace? = nil) -> PlanStatus {
    let limit = plan == "premium" ? 100 : 5
    return PlanStatus(
        plan: plan,
        subscription: .init(active: false, productId: nil, expiresAt: nil, willRenew: nil, periodType: nil),
        grace: grace ?? .init(active: false, endsAt: nil, startedNow: false, showNotice: false),
        usage: .init(optimizationsUsed: used, optimizationsLimit: limit, unlimited: plan == "premium",
                     remaining: max(limit - used, 0), resetsAt: resetsAt),
        limits: limits,
        guestOptimizationsPerSession: 1
    )
}

private func plan(_ id: String, months: Int, price: Decimal, kind: PlanKind) -> PlanOption {
    PlanOption(id: id, productId: id, kind: kind, title: months == 1 ? "Monthly" : "\(months) months",
               priceText: "₹\(price)", price: price, months: months, perMonthText: nil, trialText: nil,
               periodText: months == 1 ? "month" : "\(months) months")
}

/// Empty settings for each test, so nothing carries over between runs
private func freshDefaults() -> UserDefaults {
    UserDefaults(suiteName: "SubscriptionTests.\(UUID().uuidString)")!
}

@MainActor
private func signedInStore(_ plans: FakePlans, purchases: FakePurchases = FakePurchases()) async -> SubscriptionStore {
    let store = SubscriptionStore(client: purchases, service: plans, defaults: freshDefaults())
    store.accessToken = { "token" }
    await store.signedIn(UUID())
    return store
}

// MARK: - Plan Status

@MainActor
struct PlanStatusTests {

    @Test func decodesTheBackendResponse() throws {
        let json = """
        {"plan":"premium","subscription":{"active":false,"product_id":null,"expires_at":null,"will_renew":null,"period_type":null},
         "grace":{"active":true,"ends_at":"2026-12-07T10:00:00Z","started_now":true,"show_notice":true},
         "usage":{"optimizations_used":3,"optimizations_limit":100,"unlimited":true,"remaining":97,"resets_at":"2026-12-31T18:30:00Z"},
         "limits":{"free":{"max_originals":1,"max_versions":3,"optimizations":5,"unlimited":false},
                   "premium":{"max_originals":3,"max_versions":10,"optimizations":100,"unlimited":true},
                   "guest":{"max_originals":0,"max_versions":0,"optimizations":1,"unlimited":false}},
         "guest_optimizations_per_session":1}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(PlanStatus.self, from: Data(json.utf8))
        #expect(decoded.isPremium)
        #expect(decoded.grace?.startedNow == true)
        #expect(decoded.usage?.remaining == 97)
        #expect(decoded.limits["free"]?.optimizations == 5)
    }

    @Test func readsCodedServerErrors() {
        let url = URL(string: "https://example.com")!
        let limited = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil,
                                      headerFields: ["X-Error-Code": "limit_reached"])!
        let body = #"{"detail":"You've used your 5 free optimizations this month.","limit":"optimizations","resets_at":"2026-12-31T18:30:00Z"}"#
        let error = PlanLimitError(response: limited, data: Data(body.utf8))
        #expect(error?.code == .limitReached)
        #expect(error?.limit == .optimizations)
        #expect(error?.resetsAt == resetsAt)

        let premium = HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil,
                                      headerFields: ["X-Error-Code": "premium_required"])!
        let locked = PlanLimitError(response: premium, data: Data(#"{"detail":"Premium","feature":"edit_included"}"#.utf8))
        #expect(locked?.feature == "edit_included")

        let other = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: nil)!
        #expect(PlanLimitError(response: other, data: Data()) == nil)
    }
}

// MARK: - Subscription Store

@MainActor
struct SubscriptionStoreTests {

    @Test func freeUsageLineComesFromTheServer() async {
        let store = await signedInStore(FakePlans(status(used: 2)))
        #expect(!store.isPremium)
        #expect(store.usageLine == "3 of 5 free optimizations left this month")
        #expect(store.freeOptimizationsLeft == 3)
        #expect(store.resumeLimits == ResumeLimits(maxOriginals: 2, maxVersions: 6))
        #expect(store.message(for: .optimizations).contains("5 free optimizations"))
        #expect(store.message(for: .optimizations).contains("1 January"))
    }

    @Test func premiumShowsUnlimitedAndNeverThePaywall() async {
        let store = await signedInStore(FakePlans(status(plan: "premium", used: 40)))
        #expect(store.isPremium)
        #expect(store.usageLine == "Unlimited optimizations with Premium")
        #expect(store.freeOptimizationsLeft == nil)
        #expect(store.resumeLimits == ResumeLimits(maxOriginals: 4, maxVersions: 10))
        store.featureTapped(.skillsChecklist)
        #expect(store.paywall == nil)
    }

    @Test func eachLockedFeatureHasItsOwnMessage() async {
        let store = await signedInStore(FakePlans(status()))
        let features: [PremiumFeature] = [.skillsChecklist, .editIncluded, .skillGaps, .optimizations, .savedResumes]
        let messages = Set(features.map(store.message(for:)))
        #expect(messages.count == features.count)
        #expect(store.message(for: .savedResumes) == "Save up to 4 resumes and 10 tailored versions with Premium")
        store.featureTapped(.editIncluded)
        #expect(store.paywall?.feature == .editIncluded)
    }

    @Test func purchaseUnlocksAtOnceAndSyncsTheServer() async {
        let plans = FakePlans(status())
        plans.afterSync = status(plan: "premium")
        let purchases = FakePurchases()
        let premium = StoreState(premium: true, expiresAt: resetsAt, willRenew: true, productId: "m", isTrial: false)
        purchases.nextPurchase = .success(.purchased(premium))
        let store = await signedInStore(plans, purchases: purchases)
        store.showPaywall(.optimizations)

        let unlocked = await store.purchase(plan("m", months: 1, price: 199, kind: .monthly))
        #expect(unlocked)
        #expect(store.isPremium)
        #expect(plans.syncs == 1)
        #expect(store.paywall == nil)
        #expect(store.notice != nil)
    }

    @Test func cancelledAndPendingPurchasesStayFree() async {
        let purchases = FakePurchases()
        let store = await signedInStore(FakePlans(status()), purchases: purchases)
        purchases.nextPurchase = .success(.cancelled)
        #expect(await store.purchase(plan("m", months: 1, price: 199, kind: .monthly)) == false)
        #expect(store.alert == nil)
        purchases.nextPurchase = .success(.pending)
        #expect(await store.purchase(plan("m", months: 1, price: 199, kind: .monthly)) == false)
        #expect(store.alert?.title == "Waiting for approval")
        purchases.nextPurchase = .failure(.network)
        #expect(await store.purchase(plan("m", months: 1, price: 199, kind: .monthly)) == false)
        #expect(!store.isPremium)
    }

    @Test func restoreWithNothingToRestoreSaysSo() async {
        let store = await signedInStore(FakePlans(status()))
        #expect(await store.restore() == false)
        #expect(store.alert?.message == "No active subscription found for this Apple ID.")
        #expect(store.alert?.offersRetry == false)
    }

    @Test func restoreConfirmsPremiumOrOffersRetry() async {
        let purchases = FakePurchases()
        let store = await signedInStore(FakePlans(status()), purchases: purchases)
        purchases.restoreFails = true
        #expect(await store.restore() == false)
        #expect(store.alert?.offersRetry == true)
        #expect(store.busy == nil)

        purchases.restoreFails = false
        purchases.restored = StoreState(premium: true, expiresAt: .distantFuture, willRenew: true, productId: "m", isTrial: false)
        #expect(await store.restore())
        #expect(store.alert?.title == "Purchases restored")
        #expect(store.alert?.message == "Premium is active.")
        #expect(store.isPremium)
    }

    @Test func anEndedSubscriptionIsntPremiumAndIsReloadedBeforeUse() async {
        let purchases = FakePurchases()
        // RevenueCat's cache still says Premium, but its end date has passed
        purchases.state = StoreState(premium: true, expiresAt: Date().addingTimeInterval(-60), willRenew: false,
                                     productId: "m", isTrial: false)
        let store = await signedInStore(FakePlans(status()), purchases: purchases)
        #expect(!store.isPremium)
        #expect(store.planHasEnded)

        purchases.state = .none
        await store.refreshIfPlanEnded()
        #expect(!store.planHasEnded)
    }

    @Test func theServersLimitDecidesTheMessageNotTheCachedPlan() async throws {
        let plans = FakePlans(status(plan: "premium"))
        let store = await signedInStore(plans)
        #expect(store.isPremium)

        // Premium ended on the server; the app still shows Premium
        plans.status = status(plan: "free", used: 5)
        let freeLimit = PlanLimitError(code: .limitReached, message: "Out", limit: .optimizations)
        store.refresh()                      // what any plan refusal triggers
        store.optimizationRefused(freeLimit)
        for _ in 0..<50 where store.paywall == nil { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(!store.isPremium)
        #expect(store.paywall?.feature == .optimizations)

        // Fair use never opens the paywall
        store.paywall = nil
        store.optimizationRefused(PlanLimitError(code: .limitReached, message: "Fair use", limit: .fairUse))
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(store.paywall == nil)
    }

    @Test func savingsComeFromRealPrices() async {
        let purchases = FakePurchases()
        purchases.plansToReturn = [
            plan("m", months: 1, price: 199, kind: .monthly),
            plan("q", months: 3, price: 449, kind: .threeMonth),
        ]
        let store = await signedInStore(FakePlans(status()), purchases: purchases)
        await store.loadPlans()
        // 449 vs 3 × 199 = 597: 24.8% → 24
        #expect(store.savingsPercent(for: store.plans[1]) == 24)
        #expect(store.savingsPercent(for: store.plans[0]) == nil)

        purchases.plansToReturn = [plan("m", months: 1, price: 199, kind: .monthly), plan("q", months: 3, price: 597, kind: .threeMonth)]
        await store.loadPlans()
        #expect(store.savingsPercent(for: store.plans[1]) == nil)
    }

    @Test func guestsSignInBeforeThePaywall() async throws {
        let plans = FakePlans(status())
        let store = SubscriptionStore(client: FakePurchases(), service: plans, defaults: freshDefaults())
        store.accessToken = { "token" }
        var asked: PremiumFeature?
        store.requireSignIn = { asked = $0 }

        store.featureTapped(.skillsChecklist)
        #expect(asked == .skillsChecklist)
        #expect(store.paywall == nil)

        await store.signedIn(UUID())
        #expect(store.paywall?.feature == .skillsChecklist)
    }

    @Test func guestGetsOneOptimizationPerMonthAcrossLaunches() {
        let defaults = freshDefaults()
        let store = SubscriptionStore(client: FakePurchases(), service: FakePlans(status()), defaults: defaults)
        #expect(store.guestHasOptimizationLeft)
        store.recordGuestOptimization()
        #expect(!store.guestHasOptimizationLeft)
        #expect(store.usageLine == "Sign in to keep optimizing")

        // Reopening the app doesn't give another one
        let relaunched = SubscriptionStore(client: FakePurchases(), service: FakePlans(status()), defaults: defaults)
        #expect(!relaunched.guestHasOptimizationLeft)

        // A count from an earlier month doesn't apply
        defaults.set(["month": "2000-1", "used": 1], forKey: "subscription.guestOptimizations")
        let nextMonth = SubscriptionStore(client: FakePurchases(), service: FakePlans(status()), defaults: defaults)
        #expect(nextMonth.guestHasOptimizationLeft)
    }

    @Test func lastPlanShowsAtOnceOnTheNextLaunch() async {
        let defaults = freshDefaults()
        let user = UUID()
        let first = SubscriptionStore(client: FakePurchases(), service: FakePlans(status(used: 3)), defaults: defaults)
        first.accessToken = { "token" }
        await first.signedIn(user)

        // The backend can't be reached on the next launch
        let offline = FakePlans(status())
        offline.fails = true
        let next = SubscriptionStore(client: FakePurchases(), service: offline, defaults: defaults)
        next.accessToken = { "token" }
        await next.signedIn(user)
        #expect(next.usageLine == "2 of 5 free optimizations left this month")

        // Not for another account, and not after signing out
        let other = SubscriptionStore(client: FakePurchases(), service: offline, defaults: defaults)
        await other.signedIn(UUID())
        #expect(other.status == nil)
        next.signedOut()
        let afterSignOut = SubscriptionStore(client: FakePurchases(), service: offline, defaults: defaults)
        await afterSignOut.signedIn(user)
        #expect(afterSignOut.status == nil)
    }

    @Test func graceCountsAsPremiumAndItsNoticeShowsOnce() async {
        let plans = FakePlans(status(plan: "premium", grace: .init(active: true, endsAt: resetsAt, startedNow: true, showNotice: true)))
        let store = await signedInStore(plans)
        #expect(store.isPremium)
        #expect(store.isInGrace)
        #expect(store.showsGraceNotice)
        store.graceNoticeSeen()
        #expect(!store.showsGraceNotice)
        // A free-week user may still open the paywall to keep Premium
        store.showPaywall(.graceNotice)
        #expect(store.paywall?.feature == .graceNotice)
    }

    @Test func signOutLogsOutOfRevenueCatAndForgetsThePlan() async {
        let purchases = FakePurchases()
        let store = await signedInStore(FakePlans(status(plan: "premium")), purchases: purchases)
        #expect(purchases.loggedIn.count == 1)
        store.signedOut()
        #expect(!store.isPremium)
        #expect(store.status == nil || store.status?.plan == "free" || store.isSignedIn == false)
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(purchases.loggedOut == 1)
    }

    @Test func freeFallbackLimitsDontOverridePlanLimits() {
        let manager = ResumeManager(resumes: nil, applications: nil)
        manager.applyPlanLimits(ResumeLimits(maxOriginals: 3, maxVersions: 10))
        #expect(manager.limits == ResumeLimits(maxOriginals: 3, maxVersions: 10))
    }
}
