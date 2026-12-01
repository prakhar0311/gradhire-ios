import SwiftUI

struct JobDetailView: View {

    let job: Job

    @EnvironmentObject var resumeManager: ResumeManager
    @EnvironmentObject private var tracker: TrackerStore
    @EnvironmentObject private var router: AppRouter

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showFullDescription = false
    @State private var navigateToOptimize = false
    @State private var showUploadAlert = false

    var cleanedDescription: String {
        job.description
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var shortDescription: String {
        if cleanedDescription.count <= 350 { return cleanedDescription }
        let index = cleanedDescription.index(cleanedDescription.startIndex, offsetBy: 350)
        return String(cleanedDescription[..<index]) + "..."
    }

    var displayDescription: String {
        showFullDescription ? cleanedDescription : shortDescription
    }

    private var scoreColor: Color { AppTheme.scoreColor(job.matchScore ?? 0) }
    private var scoreSoftColor: Color { AppTheme.scoreSoftColor(job.matchScore ?? 0) }

    private var scoreLabel: String {
        switch job.matchScore {
        case (85...100)?: return "Strong match — ready to apply"
        case (65..<85)?:  return "Good match — minor gaps"
        default:          return "Low match — optimize first"
        }
    }

    var body: some View {
        ZStack {

            AppBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {

                    headerCard
                    descriptionCard
                    actionButtons

                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { Telemetry.log(.jobDetailViewed) }
        .toolbarBackground(AppTheme.background, for: .navigationBar)
        // A plain title, drawn by iOS: a SwiftUI title view in the bar could be built
        // without the app's environment objects during a push and crash
        .navigationTitle("Job Details")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                // Handed over explicitly: bar items are hosted outside this view
                TrackJobButton(job: job)
                    .environmentObject(tracker)
            }
        }
        .navigationDestination(isPresented: $navigateToOptimize) {
            OptimizeResumeView(job: job)
        }
        .alert("Upload Your Resume", isPresented: $showUploadAlert) {
            Button("Upload Resume") {
                router.show(.resume)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Upload a resume to optimize it for this job.")
        }
    }
}

// MARK: - Sections

private extension JobDetailView {

    var headerCard: some View {
        detailCard {
            VStack(alignment: .leading, spacing: 16) {

                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                layout {

                    Image(systemName: "building.2.fill")
                        .font(.title2)
                        .foregroundColor(AppTheme.accent)
                        .frame(width: 52, height: 52)
                        .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(job.title)
                            .font(.title3.bold())
                            .foregroundColor(AppTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(job.company)
                            .font(.subheadline)
                            .foregroundColor(AppTheme.textSecondary)

                        Text(job.location)
                            .font(.footnote)
                            .foregroundColor(AppTheme.textTertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let matchScore = job.matchScore {
                        DarkMatchRing(score: matchScore)
                    }
                }

                let status = tracker.status(for: job.id)
                if status != nil || job.experienceLabel != nil || job.contractLabel != nil || job.postedAgoText != nil {
                    ChipFlowLayout(spacing: 6) {
                        if let status {
                            StatusBadge(status: status)
                        }
                        if let experience = job.experienceLabel {
                            DarkTag(text: experience, teal: false)
                        }
                        if let contract = job.contractLabel {
                            DarkTag(text: contract, teal: false)
                        }
                        if let postedAgo = job.postedAgoText {
                            DarkTag(text: postedAgo, teal: true)
                        }
                    }
                }

                // Score pill (only resume-matched jobs have a score)
                if let matchScore = job.matchScore {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.footnote)
                            .accessibilityHidden(true)

                        Text("Quick match \(matchScore)% — \(scoreLabel)")
                            .font(.footnote.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundColor(scoreColor)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(scoreSoftColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    var descriptionCard: some View {
        detailCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Job Description", systemImage: "doc.text.fill")
                    .textCase(.uppercase)
                    .sectionLabelStyle()
                    .accessibilityAddTraits(.isHeader)

                Text(displayDescription)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textPrimary)
                    .lineSpacing(4)

                if cleanedDescription.count > 350 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            showFullDescription.toggle()
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Text(showFullDescription ? "Show less" : "Read more")
                                .font(.subheadline.weight(.semibold))
                            Image(systemName: showFullDescription ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundColor(AppTheme.accent)
                    }
                }
            }
        }
    }

    var actionButtons: some View {
        VStack(spacing: 10) {

            // Optimize: the primary action
            Button {
                if resumeManager.resumeText == nil || resumeManager.resumeText!.isEmpty {
                    showUploadAlert = true
                } else {
                    navigateToOptimize = true
                }
            } label: {
                Label("Optimize Resume for this Job", systemImage: "sparkles")
                    .multilineTextAlignment(.center)
            }
            .buttonStyle(PrimaryButtonStyle())

            // "3 of 5 free optimizations left this month"
            OptimizationUsageLine()

            // Apply button (opens the browser)
            ApplyLinkButton(job: job) {
                Label("Apply / View Posting", systemImage: "arrow.up.right.square")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .foregroundColor(AppTheme.textPrimary)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )
            }
        }
    }

    // MARK: Helpers

    func detailCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 18, cornerRadius: 18)
    }
}
