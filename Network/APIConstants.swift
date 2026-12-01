import Foundation

// Constant URLs only; nonisolated so repositories off the main actor can read them.
nonisolated enum APIConstants {

    // ✅ Railway Backend Base URL
    static let baseURL = "https://gradhire-backend.onrender.com"
    


    // MARK: - Resume
    static let uploadResume = "\(baseURL)/resume/upload"
    static let resumeAnalysis = "\(baseURL)/resume/analysis"
    static let resumeOptimizeV2 = "\(baseURL)/resume/optimize-v2"
    static let resumeRender = "\(baseURL)/resume/render"
    static let resumeConfirmSkills = "\(baseURL)/resume/confirm-skills"

    // MARK: - Subscription
    static let subscriptionStatus = "\(baseURL)/subscription/status"
    static let subscriptionSync = "\(baseURL)/subscription/sync"
    static let graceNoticeSeen = "\(baseURL)/subscription/grace-notice-seen"
    static let skillGaps = "\(baseURL)/insights/skill-gaps"

    // MARK: - Account
    static let deleteAccount = "\(baseURL)/account"
    static let ensureJob = "\(baseURL)/jobs/ensure"

    // MARK: - Jobs
    static let jobsFromResume = "\(baseURL)/jobs/from-resume"
    static let jobsForResume = "\(baseURL)/jobs/for-resume"
    static let newGradJobs = "\(baseURL)/jobs/new-grad"
    static let jobsMatch = "\(baseURL)/jobs/match"

    // MARK: - Timeouts
    // The free-tier backend can take about a minute to wake from sleep, then
    // still has to do the work: wait up to 90s for it to answer, 3 minutes
    // for the whole request.
    static let requestTimeout: TimeInterval = 90
    static let resourceTimeout: TimeInterval = 180
}

