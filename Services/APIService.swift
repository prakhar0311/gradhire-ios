import Foundation

final class APIService {
    
    static let shared = APIService()
    private init() {}

    /// The signed-in user's access token (nil for guests). Sent with
    /// requests whose result depends on the user's plan.
    var accessToken: () async -> String? = { nil }
    /// Called on every plan limit or Premium-only refusal, so the whole app
    /// picks up the user's real plan at once
    var onPlanError: (PlanLimitError) -> Void = { _ in }
    
    // MARK: - Shared Session (Production Config)
    
    // Long enough for the free-tier backend to wake up (see APIConstants)
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = APIConstants.requestTimeout
        config.timeoutIntervalForResource = APIConstants.resourceTimeout
        return URLSession(configuration: config)
    }()

    // MARK: - Server Warm-up

    /// Fire-and-forget request so a sleeping backend starts waking up while the
    /// user is still picking a file. Failures are ignored.
    func warmUpServer() async {
        guard let url = URL(string: APIConstants.baseURL) else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = APIConstants.requestTimeout
        _ = try? await session.backendData(for: request)
    }
    
    // MARK: - Resume Analysis (Optimize screen)

    /// Signed-in users pass their saved resume and the job, so the result is
    /// stored and reopening is instant.
    struct AnalysisAccount {
        let resumeId: UUID
        let jobId: UUID
        let accessToken: String
    }

    /// Step 1: the job's keywords, matched vs missing, the original's score,
    /// and the stored full result if this pair was optimized before.
    func analyzeResume(
        resumeText: String,
        jobDescription: String,
        job: Job? = nil,
        account: AnalysisAccount?
    ) async throws -> AnalysisStart {
        let data = try await postAnalysis(
            to: APIConstants.resumeAnalysis, resumeText: resumeText, jobDescription: jobDescription, job: job,
            account: account
        )
        do {
            var start = try Self.analysisDecoder.decode(AnalysisStart.self, from: data)
            if var result = start.result {
                result.optimizedResumeJSON = Self.optimizedResumeJSON(in: data, path: ["result"])
                start = AnalysisStart(analysis: start.analysis, result: result)
            }
            return start
        } catch {
            throw JobAPIError.invalidResponse
        }
    }

    /// Step 2: rewritten bullets, the optimized resume and its score.
    func optimizeResume(
        resumeText: String,
        jobDescription: String,
        job: Job? = nil,
        account: AnalysisAccount?
    ) async throws -> OptimizationOutcome {
        let data = try await postAnalysis(
            to: APIConstants.resumeOptimizeV2, resumeText: resumeText, jobDescription: jobDescription, job: job,
            account: account
        )
        do {
            var outcome = try Self.analysisDecoder.decode(OptimizationOutcome.self, from: data)
            outcome.optimizedResumeJSON = Self.optimizedResumeJSON(in: data, path: [])
            return outcome
        } catch {
            throw JobAPIError.invalidResponse
        }
    }

    /// The one-page PDF of the optimized resume. `keywords` decide which
    /// bullets and projects are kept when trimming; `include` is the user's
    /// own choice. Throws ResumeOverflowError when that choice doesn't fit.
    func renderResume(
        resumeJSON: Data,
        keywords: [String],
        include: IncludeChoice?,
        jobDescription: String? = nil
    ) async throws -> RenderedResume {
        guard let url = URL(string: APIConstants.resumeRender),
              let resume = try? JSONSerialization.jsonObject(with: resumeJSON) else {
            throw JobAPIError.invalidResponse
        }

        var body: [String: Any] = ["resume": resume, "keywords": Array(keywords.prefix(40))]
        if let include {
            body["include"] = include.json
            // Re-score exactly the PDF the user chose
            if let jobDescription { body["job_description"] = jobDescription }
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "POST"
        request.timeoutInterval = APIConstants.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        // "Edit what's included" is checked against the user's plan
        if include != nil, let token = await accessToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.backendData(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw JobAPIError.from(error)
        }

        guard let http = response as? HTTPURLResponse else { throw JobAPIError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            if let planError = planLimitError(http, data) { throw planError }
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let detail = json?["detail"] as? String
            if http.statusCode == 422, json?["overflow_lines"] != nil, let detail {
                throw ResumeOverflowError(message: detail)
            }
            throw JobAPIError.server(detail ?? "Couldn't create the PDF (error \(http.statusCode)). Please try again.")
        }

        guard let header = http.value(forHTTPHeaderField: "X-Resume-Layout"),
              let layout = try? Self.analysisDecoder.decode(ResumeLayout.self, from: Data(header.utf8)),
              data.starts(with: Data("%PDF".utf8)) else {
            throw JobAPIError.invalidResponse
        }
        let score = http.value(forHTTPHeaderField: "X-Resume-Score")
            .flatMap { try? Self.analysisDecoder.decode(AnalysisScore.self, from: Data($0.utf8)) }
        return RenderedResume(pdf: data, layout: layout, score: score)
    }

    private static let analysisDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    /// The "optimized_resume" object, kept as raw JSON for the PDF.
    private static func optimizedResumeJSON(in data: Data, path: [String]) -> Data? {
        guard var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for key in path {
            guard let next = object[key] as? [String: Any] else { return nil }
            object = next
        }
        guard let resume = object["optimized_resume"] as? [String: Any] else { return nil }
        return try? JSONSerialization.data(withJSONObject: resume)
    }

    private func postAnalysis(
        to endpoint: String,
        resumeText: String,
        jobDescription: String,
        job: Job?,
        account: AnalysisAccount?,
        extraBody: [String: Any] = [:]
    ) async throws -> Data {
        guard let url = URL(string: endpoint) else { throw JobAPIError.invalidResponse }

        var body: [String: Any] = [
            "resume_text": resumeText,
            "job_description": jobDescription
        ]
        if let job {
            // A summary that lists no requirements is tailored to the role's usual ones
            body["job_title"] = String(job.title.prefix(200))
            body["job_company"] = String(job.company.prefix(200))
            if let type = job.contractTime { body["job_type"] = String(type.prefix(40)) }
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "POST"
        request.timeoutInterval = APIConstants.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let account {
            body["resume_id"] = account.resumeId.uuidString.lowercased()
            body["job_id"] = account.jobId.uuidString.lowercased()
            request.setValue("Bearer \(account.accessToken)", forHTTPHeaderField: "Authorization")
        } else if let token = await accessToken() {
            // Signed in without a saved resume: still counted to the account
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in extraBody { body[key] = value }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.backendData(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw JobAPIError.from(error)
        }

        guard let http = response as? HTTPURLResponse else { throw JobAPIError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            if let planError = planLimitError(http, data) {
                Telemetry.log(.limitReached(limit: planError.limit == .fairUse ? .fairUse : .optimizations))
                throw planError
            }
            if http.statusCode == 429 { Telemetry.log(.limitReached(limit: .aiUsage)) }
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            if http.value(forHTTPHeaderField: "X-Error-Code") == JobRequirementsMissingError.code {
                throw JobRequirementsMissingError(
                    message: detail ?? "This job's summary doesn't list its requirements, so there's nothing specific to tailor your resume to."
                )
            }
            // The server's own reason (rate limit, "couldn't rewrite reliably", ...)
            if let detail {
                throw JobAPIError.server(detail)
            }
            throw JobAPIError.server("Resume analysis failed (error \(http.statusCode)). Please try again.")
        }
        return data
    }

    /// "Do you have these skills?" (Premium): the result with the skills the
    /// user confirmed added and scored the same way.
    func confirmSkills(
        _ skills: [String],
        resumeText: String,
        jobDescription: String,
        job: Job? = nil,
        account: AnalysisAccount?
    ) async throws -> OptimizationOutcome {
        let data = try await postAnalysis(
            to: APIConstants.resumeConfirmSkills, resumeText: resumeText, jobDescription: jobDescription, job: job,
            account: account, extraBody: ["confirmed": skills.prefix(10).map { ["name": $0] }]
        )
        do {
            var outcome = try Self.analysisDecoder.decode(OptimizationOutcome.self, from: data)
            outcome.optimizedResumeJSON = Self.optimizedResumeJSON(in: data, path: [])
            return outcome
        } catch {
            throw JobAPIError.invalidResponse
        }
    }

    // MARK: - Subscription (plan, limits, usage)

    private static let planDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// The user's plan, limits and this month's usage (limits only for guests).
    func planStatus(accessToken: String?) async throws -> PlanStatus {
        try await planRequest(APIConstants.subscriptionStatus, method: "GET", accessToken: accessToken)
    }

    /// Right after a purchase or restore: the server reads RevenueCat now.
    func syncSubscription(accessToken: String) async throws -> PlanStatus {
        try await planRequest(APIConstants.subscriptionSync, method: "POST", accessToken: accessToken)
    }

    func graceNoticeSeen(accessToken: String) async throws {
        _ = try await planData(APIConstants.graceNoticeSeen, method: "POST", accessToken: accessToken)
    }

    /// Premium: the skills most often missing across a resume's matches.
    func skillGaps(resumeId: UUID, accessToken: String) async throws -> SkillGapInsights {
        var components = URLComponents(string: APIConstants.skillGaps)
        components?.queryItems = [URLQueryItem(name: "resume_id", value: resumeId.uuidString.lowercased())]
        let data = try await planData(components?.url?.absoluteString ?? "", method: "GET", accessToken: accessToken)
        guard let insights = try? Self.planDecoder.decode(SkillGapInsights.self, from: data) else {
            throw JobAPIError.invalidResponse
        }
        return insights
    }

    private func planRequest(_ endpoint: String, method: String, accessToken: String?) async throws -> PlanStatus {
        let data = try await planData(endpoint, method: method, accessToken: accessToken)
        guard let status = try? Self.planDecoder.decode(PlanStatus.self, from: data) else {
            throw JobAPIError.invalidResponse
        }
        return status
    }

    private func planData(_ endpoint: String, method: String, accessToken: String?) async throws -> Data {
        guard let url = URL(string: endpoint) else { throw JobAPIError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.timeoutInterval = APIConstants.requestTimeout
        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.backendData(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw JobAPIError.from(error)
        }
        guard let http = response as? HTTPURLResponse else { throw JobAPIError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            if let planError = planLimitError(http, data) { throw planError }
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw JobAPIError.server(detail ?? "Something went wrong (error \(http.statusCode)). Please try again.")
        }
        return data
    }

    /// A plan limit or Premium-only refusal (nil for any other error)
    private func planLimitError(_ http: HTTPURLResponse, _ data: Data) -> PlanLimitError? {
        guard let error = PlanLimitError(response: http, data: data) else { return nil }
        onPlanError(error)
        return error
    }

    // MARK: - Upload Resume
    
    func uploadResume(
        pdfData: Data,
        completion: @escaping @MainActor @Sendable (Result<String, Error>) -> Void
    ) {
        
        guard let url = URL(string: APIConstants.uploadResume) else {
            completion(.failure(NSError(
                domain: "API",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid server URL"]
            )))
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = APIConstants.requestTimeout // allow for a backend cold start
        
        let boundary = UUID().uuidString
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )
        
        var body = Data()
        
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append(
            "Content-Disposition: form-data; name=\"file\"; filename=\"resume.pdf\"\r\n"
                .data(using: .utf8)!
        )
        body.append("Content-Type: application/pdf\r\n\r\n".data(using: .utf8)!)
        
        body.append(pdfData)
        
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body
        
        BackendStatus.shared.requestStarted()
        session.dataTask(with: request) { data, response, error in
            
            Task { @MainActor in
                BackendStatus.shared.requestFinished(response)
                
                if let error = error {
                    completion(.failure(error))
                    return
                }
                
                guard let http = response as? HTTPURLResponse else {
                    completion(.failure(NSError(
                        domain: "Upload",
                        code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "Invalid response"]
                    )))
                    return
                }
                
                guard let data = data else {
                    completion(.failure(NSError(
                        domain: "Upload",
                        code: -3,
                        userInfo: [NSLocalizedDescriptionKey: "No response"]
                    )))
                    return
                }
                
                // ✅ Forward backend error messages (clean message)
                guard (200...299).contains(http.statusCode) else {
                    
                    var message = "Upload failed"
                    
                    // Try extracting FastAPI error message
                    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let detail = json["detail"] as? String {
                        message = detail
                    }
                    
                    completion(.failure(NSError(
                        domain: "Server",
                        code: http.statusCode,
                        userInfo: [NSLocalizedDescriptionKey: message]
                    )))
                    return
                }
                
                
                do {
                    let json =
                    try JSONSerialization.jsonObject(with: data)
                    as? [String: Any]
                    
                    guard let text = json?["text"] as? String else {
                        throw NSError(
                            domain: "Upload",
                            code: -4,
                            userInfo: [NSLocalizedDescriptionKey:
                                        "Invalid server response"]
                        )
                    }
                    
                    completion(.success(text))
                    
                } catch {
                    completion(.failure(error))
                }
            }
            
        }.resume()
    }
}
