import SwiftUI
import UniformTypeIdentifiers

struct UploadResumeView: View {

    @EnvironmentObject var resumeManager: ResumeManager
    @EnvironmentObject var matchedJobs: MatchedJobsViewModel
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var session: AppSession

    @State private var showPicker = false
    @State private var isUploading = false
    @State private var errorMessage: String?
    @StateObject private var network = NetworkMonitor.shared
    @State private var showRetry = false
    @StateObject private var backend = BackendStatus.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showAIConsent = false
    @State private var isSaving = false

    private static let maxFileSize = 5 * 1024 * 1024

    // Asked once, before the first resume is sent to GradHire's server and OpenAI
    @AppStorage("ai_data_consent_v1") private var hasAIConsent = false

    // Text scales with Dynamic Type
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 38
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 15
    @ScaledMetric(relativeTo: .headline) private var buttonSize: CGFloat = 16
    @ScaledMetric(relativeTo: .footnote) private var noteSize: CGFloat = 12

    struct CountryOption: Identifiable {
        let id = UUID()
        let label: String
        let code: String
        let enabled: Bool
    }

    let countries: [CountryOption] = [
        CountryOption(label: "🇮🇳 India", code: "in", enabled: true),
//        CountryOption(label: "🇺🇸 USA",   code: "us", enabled: false)
    ]

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    hero

                    if resumeManager.hasResume {
                        currentResumeCard
                    }

                    VStack(spacing: 16) {
                        // Shown once there's more than one country to choose
                        if countries.filter(\.enabled).count > 1 {
                            countryPicker
                        }
                        uploadButton
                        dataUseNote
                        statusSection
                    }
                    .card(padding: 18, cornerRadius: 18)

                    browseAllJobsButton
                    trustBadges
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                ThemeToggleButton()
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                AccountButton()
            }
        }
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false,
            onCompletion: handleFileImport
        )
        .sheet(isPresented: $showAIConsent) {
            AIConsentSheet(
                onAgree: {
                    hasAIConsent = true
                    showAIConsent = false
                    // Let the sheet finish dismissing before presenting the picker
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        showPicker = true
                    }
                },
                onCancel: { showAIConsent = false }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 12) {
            AppLogo(size: 60)
            Text("GradHire")
                .font(.system(size: titleSize, weight: .bold))
                .foregroundColor(AppTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(resumeManager.hasResume
                 ? "Upload a new resume any time to refresh your matches"
                 : "Upload your resume to find fresher jobs that match it")
                .font(.system(size: bodySize))
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    // MARK: - Current Resume

    private var currentResumeCard: some View {
        let status: String = session.isGuest
            ? "For this session only"
            : "Active · saved to your account"

        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            Image(systemName: "doc.text.fill")
                .font(.title3)
                .foregroundColor(AppTheme.teal)
                .frame(width: 44, height: 44)
                .background(AppTheme.tealSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(resumeManager.fileName ?? "Your resume")
                    .font(.system(size: bodySize, weight: .semibold))
                    .foregroundColor(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(status)
                    .font(.system(size: noteSize))
                    .foregroundColor(AppTheme.textSecondary)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }

            Button("See matches") { showMatches() }
                .font(.system(size: noteSize + 1, weight: .semibold))
                .foregroundColor(AppTheme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16, cornerRadius: 18)
        .accessibilityElement(children: .combine)
    }

    // MARK: - After Upload

    /// Matching loads on the jobs screen (skeletons, error, empty states).
    private func showMatches() {
        router.jobsTab = .forYou
        router.show(.jobs)
    }

    /// Signed in: every upload is saved to the account and becomes the
    /// active resume; For You then matches it.
    private func saveToAccount(pdfData data: Data, text: String, fileName: String) {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await resumeManager.saveNewOriginal(pdfData: data, text: text, fileName: fileName)
                Telemetry.log(.resumeUploaded(account: .signedIn))
                showMatches()
            } catch ResumeSaveError.originalLimit {
                session.resumeLimitPrompt = .originals
            } catch {
                errorMessage = "Your resume couldn't be saved to your account. \(JobAPIError.from(error).localizedDescription)"
                Telemetry.log(.errorShown(screen: .upload, type: ErrorKind(error)))
                showRetry = true
            }
        }
    }

    // MARK: - Country Picker

    private var countryPicker: some View {
        VStack(alignment: .leading, spacing: 10) {

            Text("SELECT COUNTRY")
                .sectionLabelStyle()

            HStack(spacing: 12) {
                ForEach(countries) { country in
                    CountryButton(
                        country: country,
                        isSelected: router.country == country.code,
                        onTap: {
                            if country.enabled { router.country = country.code }
                        }
                    )
                    .disabled(!country.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Upload Button

    private var uploadButton: some View {
        Button {
            errorMessage = nil
            showRetry = false
            // Signed in and full: say so before they pick a file
            if session.isSignedIn, resumeManager.isAtOriginalLimit {
                session.resumeLimitPrompt = .originals
            } else if hasAIConsent {
                showPicker = true
            } else {
                showAIConsent = true
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.doc.fill")
                    .font(.system(size: buttonSize, weight: .semibold))
                Text(resumeManager.hasResume ? "Upload a New Resume (PDF)" : "Upload Resume (PDF)")
                    .font(.system(size: buttonSize, weight: .semibold))
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundColor(AppTheme.onAccent)
        }
        .disabled(isUploading || isSaving)
    }

    // MARK: - Browse All Jobs

    private var browseAllJobsButton: some View {
        Button {
            router.jobsTab = .allJobs
            router.show(.jobs)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "briefcase.fill")
                    .font(.system(size: noteSize + 1, weight: .semibold))
                Text("Browse all new grad jobs")
                    .font(.system(size: bodySize - 1, weight: .semibold))
                Image(systemName: "arrow.right")
                    .font(.system(size: noteSize - 1, weight: .semibold))
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .foregroundColor(AppTheme.textPrimary)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.border, lineWidth: 1))
        }
        .disabled(isUploading || isSaving)
    }

    // MARK: - Data Use Note

    private var dataUseNote: some View {
        Text("Your resume is sent to our server and OpenAI to match jobs and suggest improvements.")
            .font(.system(size: noteSize))
            .foregroundColor(AppTheme.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    // MARK: - Status Section

    @ViewBuilder
    private var statusSection: some View {
        if isUploading && !isSaving && backend.isWaking {
            WakingNotice()

        } else if isUploading || isSaving {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(AppTheme.accent)
                Text(isSaving ? "Saving to your account…" : "Analyzing resume...")
                    .font(.system(size: noteSize + 1))
                    .foregroundColor(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(AppTheme.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

        } else if let errorMessage {
            VStack(spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundColor(AppTheme.danger)
                        .accessibilityHidden(true)
                    Text(errorMessage)
                        .font(.system(size: noteSize + 1))
                        .foregroundColor(AppTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                if showRetry {
                    Button {
                        showRetry = false
                        showPicker = true
                    } label: {
                        Text("Try Again")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.dangerSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var trustBadges: some View {
        HStack(spacing: 0) {
            ForEach(
                [
                    ("lock.shield.fill", "Secure upload"),
                    ("iphone", session.isGuest ? "Not kept after you quit" : "Kept on this device"),
                    ("doc.fill", "PDF only")
                ],
                id: \.0
            ) { icon, label in
                VStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: noteSize))
                        .accessibilityHidden(true)
                    Text(label)
                        .font(.system(size: noteSize - 1))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(AppTheme.textSecondary)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Upload

    private func handleFileImport(_ result: Result<[URL], Error>) {

        switch result {

        case .failure:
            errorMessage = "Couldn't open that file. Please choose a PDF and try again."
            Telemetry.log(.errorShown(screen: .upload, type: .unknown))
            showRetry = true

        case .success(let urls):

            guard let url = urls.first else { return }

            guard network.isConnected else {
                errorMessage = JobAPIError.offline.localizedDescription
                Telemetry.log(.errorShown(screen: .upload, type: .offline))
                showRetry = true
                return
            }

            // Read it now, into memory; a guest's resume is never written to disk
            let canAccess = url.startAccessingSecurityScopedResource()
            // Same limit as the server and storage; checked before reading it
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= Self.maxFileSize else {
                if canAccess { url.stopAccessingSecurityScopedResource() }
                errorMessage = "This PDF is larger than 5 MB. Upload a smaller file."
                Telemetry.log(.errorShown(screen: .upload, type: .invalidPDF))
                showRetry = true
                return
            }
            let data = try? Data(contentsOf: url)
            if canAccess { url.stopAccessingSecurityScopedResource() }

            guard let data, !data.isEmpty else {
                errorMessage = "GradHire couldn't read that file. Save it to the Files app first, then try again."
                Telemetry.log(.errorShown(screen: .upload, type: .invalidPDF))
                showRetry = true
                return
            }

            let fileName = url.lastPathComponent
            isUploading = true
            errorMessage = nil

            APIService.shared.uploadResume(pdfData: data) { uploadResult in

                DispatchQueue.main.async {
                    isUploading = false

                    switch uploadResult {

                    case .failure(let error):
                        // URL errors get a friendly message; backend validation
                        // errors ("not a resume", etc.) are shown as-is.
                        errorMessage = error is URLError
                            ? JobAPIError.from(error).localizedDescription
                            : error.localizedDescription
                        // Not a network error: the server rejected the file
                        Telemetry.log(.errorShown(screen: .upload, type: error is URLError ? ErrorKind(error) : .invalidPDF))
                        showRetry = true

                    case .success(let resumeText):
                        if session.isSignedIn {
                            saveToAccount(pdfData: data, text: resumeText, fileName: fileName)
                        } else {
                            resumeManager.replace(pdfData: data, text: resumeText, fileName: fileName)
                            Telemetry.log(.resumeUploaded(account: .guest))
                            matchedJobs.load(resumeData: data, country: router.country)
                            showMatches()
                        }
                    }
                }
            }
        }
    }

    private struct CountryButton: View {
        let country: CountryOption
        let isSelected: Bool
        let onTap: () -> Void

        var body: some View {
            Button(action: onTap) {
                Text(country.label)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(backgroundView)
                    .foregroundColor(foregroundColor)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }

        private var backgroundView: Color {
            isSelected ? AppTheme.accentSoft : AppTheme.surfaceMuted
        }

        private var foregroundColor: Color {
            if !country.enabled {
                return AppTheme.textTertiary
            }
            return isSelected ? AppTheme.accent : AppTheme.textSecondary
        }
    }
}

// MARK: - AI Consent Sheet

private struct AIConsentSheet: View {

    let onAgree: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            AppTheme.surface
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {

                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.headline)
                        .foregroundColor(AppTheme.accent)
                        .frame(width: 40, height: 40)
                        .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)

                    Text("Before you upload")
                        .font(.title3.bold())
                        .foregroundColor(AppTheme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                }

                VStack(alignment: .leading, spacing: 10) {
                    consentPoint(
                        icon: "server.rack",
                        text: "Your resume is sent to GradHire's server to read it and find matching jobs."
                    )
                    consentPoint(
                        icon: "brain",
                        text: "When you optimize your resume for a job, its contents and the job description are sent to OpenAI to generate suggestions."
                    )
                    consentPoint(
                        icon: "trash",
                        text: "As a guest, your resume is forgotten when you close the app. When you're signed in it stays on this device, and it's only saved to your account if you choose."
                    )
                }

                Spacer(minLength: 0)

                Button("Agree & Continue", action: onAgree)
                    .buttonStyle(PrimaryButtonStyle())

                Button(action: onCancel) {
                    Text("Cancel")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppTheme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(24)
        }
    }

    private func consentPoint(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppTheme.accent)
                .frame(width: 22)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    NavigationStack {
        UploadResumeView()
    }
    .environmentObject(ResumeManager())
    .environmentObject(MatchedJobsViewModel())
    .environmentObject(AppRouter())
}

