import SwiftUI
import PDFKit

// MARK: - Optimize Screen Components

// MARK: Card

/// The card used for every section.
struct OptimizeCard<Content: View>: View {

    var title: String? = nil
    var icon: String? = nil
    var tint: Color = AppTheme.accent
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                HStack(spacing: 7) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(tint)
                    }
                    Text(title)
                        .sectionLabelStyle()
                }
                .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18, cornerRadius: 18)
    }
}

// MARK: Staggered Entrance

private struct Entrance: ViewModifier {
    let index: Int
    let isVisible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content
                .opacity(isVisible ? 1 : 0)
                .offset(y: isVisible ? 0 : 18)
                .animation(.spring(response: 0.55, dampingFraction: 0.86).delay(Double(index) * 0.07), value: isVisible)
        }
    }
}

extension View {
    func entrance(_ index: Int, visible: Bool) -> some View {
        modifier(Entrance(index: index, isVisible: visible))
    }
}

// MARK: Progress Steps

/// The real steps: step 1 is the analysis request, step 2 the rewrite.
struct OptimizeProgressCard: View {

    let phase: OptimizeResumeViewModel.Phase
    @StateObject private var backend = BackendStatus.shared

    private struct Step: Identifiable {
        let id: Int
        let title: String
        let detail: String
    }

    private let steps = [
        Step(id: 0, title: "Analyzing the job description", detail: "Finding the skills and tools it asks for"),
        Step(id: 1, title: "Matching keywords to your resume", detail: "Checking your resume for each one"),
        Step(id: 2, title: "Rewriting your bullets", detail: "Using only what's in your resume"),
        Step(id: 3, title: "Re-scoring", detail: "Same scoring for before and after"),
    ]

    private func state(of step: Step) -> StepState {
        switch phase {
        case .analyzing: return step.id <= 1 ? .active : .pending
        case .rewriting: return step.id <= 1 ? .done : .active
        case .done:      return .done
        default:         return .pending
        }
    }

    var body: some View {
        OptimizeCard(title: "OPTIMIZING", icon: "sparkles") {
            VStack(alignment: .leading, spacing: 14) {
                if backend.isWaking {
                    WakingNotice()
                }
                ForEach(steps) { step in
                    StepRow(title: step.title, detail: step.detail, state: state(of: step))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum StepState { case pending, active, done }

private struct StepRow: View {
    let title: String
    let detail: String
    let state: StepState

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(state == .done ? AppTheme.successSoft : AppTheme.surfaceMuted)
                    .frame(width: 26, height: 26)
                switch state {
                case .done:
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(AppTheme.success)
                case .active:
                    ProgressView()
                        .controlSize(.small)
                        .tint(AppTheme.accent)
                case .pending:
                    Circle()
                        .fill(AppTheme.textTertiary)
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title + (state == .active ? "…" : ""))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(state == .pending ? AppTheme.textTertiary : AppTheme.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(state == .pending ? AppTheme.textTertiary : AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityLabel("\(title), \(state == .done ? "done" : state == .active ? "in progress" : "waiting")")
    }
}

/// "Keywords 50% → 62%", "Required skills 6/10", "Bullets Medium → Strong"
struct ScoreBreakdownView: View {

    let before: ScoreBreakdown
    let after: ScoreBreakdown?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 8) {
            row("Keyword evidence", "\(before.keywordEvidence)%", after.map { "\($0.keywordEvidence)%" },
                better: (after?.keywordEvidence ?? 0) > before.keywordEvidence)
            row("Required skills", "\(before.requiredPresent)/\(before.requiredTotal)",
                after.map { "\($0.requiredPresent)/\($0.requiredTotal)" },
                better: (after?.requiredPresent ?? 0) > before.requiredPresent)
            row("Bullet strength", before.bulletStrength, after?.bulletStrength,
                better: rank(after?.bulletStrength) > rank(before.bulletStrength))
            row("Relevance", "\(before.relevance)/5", after.map { "\($0.relevance)/5" },
                better: (after?.relevance ?? 0) > before.relevance)
        }
    }

    private func rank(_ label: String?) -> Int {
        switch label {
        case "Strong": return 3
        case "Medium": return 2
        case "Weak":   return 1
        default:       return 0
        }
    }

    private func row(_ title: String, _ from: String, _ to: String?, better: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(title)
                .font(.footnote)
                .foregroundColor(AppTheme.textSecondary)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack(spacing: 8) {
                Text(from)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(to == nil ? AppTheme.textPrimary : AppTheme.textTertiary)
                if let to {
                    Image(systemName: "arrow.right")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(AppTheme.textTertiary)
                    Text(to)
                        .font(.footnote.weight(.bold))
                        .foregroundColor(better ? AppTheme.success : AppTheme.textPrimary)
                }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Keywords

struct KeywordsCard: View {

    /// Added or strengthened by this optimization
    let added: [String]
    /// Already in the resume
    let had: [String]

    var body: some View {
        OptimizeCard(title: "ATS KEYWORDS", icon: "tag.fill", tint: AppTheme.teal) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(added.isEmpty ? had.count : added.count)")
                        .font(.title2.bold())
                        .foregroundColor(AppTheme.textPrimary)
                    Text(added.isEmpty
                         ? "of this job's keywords are already in your resume"
                         : "keyword\(added.count == 1 ? "" : "s") added or strengthened for this job")
                        .font(.footnote)
                        .foregroundColor(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)

                ChipFlowLayout(spacing: 8) {
                    ForEach(added, id: \.self) { name in
                        KeywordChip(name: name, isNew: true)
                    }
                    ForEach(had, id: \.self) { name in
                        KeywordChip(name: name, isNew: false)
                    }
                }

                HStack(spacing: 14) {
                    if !added.isEmpty { legend(filled: true, text: "Added or strengthened") }
                    if !had.isEmpty { legend(filled: false, text: "Already in your resume") }
                }
                .accessibilityHidden(true)
            }
        }
    }

    private func legend(filled: Bool, text: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(filled ? AppTheme.teal : .clear)
                .overlay(Circle().stroke(filled ? AppTheme.teal : AppTheme.textTertiary, lineWidth: 1))
                .frame(width: 8, height: 8)
            Text(text)
                .font(.caption)
                .foregroundColor(AppTheme.textSecondary)
        }
    }
}

private struct KeywordChip: View {
    let name: String
    /// Added or strengthened by this optimization
    let isNew: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: isNew ? "arrow.up" : "checkmark")
                .font(.caption2.weight(.bold))
            Text(name)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundColor(isNew ? AppTheme.teal : AppTheme.textSecondary)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(isNew ? AppTheme.tealSoft : AppTheme.surface, in: Capsule())
        .overlay(Capsule().stroke(isNew ? .clear : AppTheme.border, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(isNew ? "added or strengthened" : "already in your resume")")
    }
}

// MARK: Bullets (before / after)

struct BulletComparisonCard: View {

    let bullet: BulletRewrite
    @State private var expanded = false

    private var isLong: Bool { bullet.improved.count > 170 || bullet.original.count > 170 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !bullet.heading.isEmpty {
                Text(bullet.heading.uppercased())
                    .sectionLabelStyle()
                    .lineLimit(2)
            }

            VStack(alignment: .leading, spacing: 4) {
                label("BEFORE", color: AppTheme.textTertiary)
                Text(bullet.original)
                    .font(.footnote)
                    .foregroundColor(AppTheme.textSecondary)
                    .lineLimit(expanded || !isLong ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 4) {
                label("AFTER", color: AppTheme.teal)
                Text(WordDiff.highlighted(original: bullet.original, improved: bullet.improved))
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textPrimary)
                    .lineLimit(expanded || !isLong ? nil : 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.tealSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if isLong {
                Button(expanded ? "Show less" : "Show more") {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                }
                .font(.footnote.weight(.semibold))
                .foregroundColor(AppTheme.accent)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func label(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1)
            .foregroundColor(color)
    }
}

// MARK: Word Diff

/// Highlights the words the rewrite changed (longest common subsequence
/// of words), and any [placeholder] the user should fill in.
enum WordDiff {

    static func highlighted(original: String, improved: String) -> AttributedString {
        let oldWords = original.split(separator: " ").map { normalize(String($0)) }
        let newTokens = improved.split(separator: " ").map(String.init)
        let newWords = newTokens.map { normalize($0) }

        let kept = commonWords(oldWords, newWords)

        var result = AttributedString()
        for (index, token) in newTokens.enumerated() {
            var piece = AttributedString(token)
            if token.contains("[") || token.contains("]") {
                piece.foregroundColor = AppTheme.warning
                piece.font = .subheadline.weight(.bold)
            } else if !kept.contains(index) {
                piece.foregroundColor = AppTheme.teal
                piece.font = .subheadline.weight(.semibold)
            }
            result += piece
            if index < newTokens.count - 1 { result += AttributedString(" ") }
        }
        return result
    }

    private static func normalize(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }

    /// Indexes in `b` that are part of a longest common subsequence with `a`.
    private static func commonWords(_ a: [String], _ b: [String]) -> Set<Int> {
        guard !a.isEmpty, !b.isEmpty else { return [] }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var kept = Set<Int>()
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                kept.insert(j); i += 1; j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return kept
    }
}

// MARK: Error

struct OptimizeErrorCard: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        OptimizeCard {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title)
                    .foregroundColor(AppTheme.warning)
                    .accessibilityHidden(true)
                Text("Couldn't optimize your resume")
                    .font(.headline)
                    .foregroundColor(AppTheme.textPrimary)
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again", action: retry)
                    .buttonStyle(SecondaryButtonStyle())
            }
            .frame(maxWidth: .infinity)
        }
    }
}


// MARK: Requirements Missing

/// The job's summary lists no requirements: look at the full posting and
/// paste them, instead of a retry that can't help.
struct RequirementsMissingCard: View {
    let job: Job
    let message: String
    let onPaste: () -> Void

    @State private var postingURL: URL?

    var body: some View {
        OptimizeCard {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.title2.weight(.semibold))
                    .foregroundColor(AppTheme.accent)
                    .frame(width: 52, height: 52)
                    .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)

                Text("Add the job's requirements")
                    .font(.title3.bold())
                    .foregroundColor(AppTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Text(message)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Open the full posting, copy the skills and qualifications it asks for, and paste them here.")
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onPaste) {
                    Label("Paste requirements", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 4)

                if let url = ApplyLinkButton<Text>.applyURL(job.applyURL) {
                    Button {
                        postingURL = url
                    } label: {
                        Label("View full posting", systemImage: "safari")
                    }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                }
            }
        }
        .sheet(item: $postingURL) { url in
            SafariView(url: url)
        }
    }
}

// MARK: Brief Listing

/// The job's listing named no requirements, so the resume was tailored to
/// the role in general. Adding them from the full posting is optional.
struct BriefListingNote: View {
    let job: Job
    let onAdd: () -> Void

    @State private var postingURL: URL?

    var body: some View {
        OptimizeCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle.fill")
                        .font(.body)
                        .foregroundColor(AppTheme.accent)
                        .accessibilityHidden(true)
                    Text("This job's listing is brief, so we tailored your resume to the role in general. For a more precise match, add the requirements from the full posting.")
                        .font(.subheadline)
                        .foregroundColor(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { buttons }
                    VStack(alignment: .leading, spacing: 10) { buttons }
                }
            }
        }
        .sheet(item: $postingURL) { url in
            SafariView(url: url)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: onAdd) {
            Label("Add requirements", systemImage: "plus")
        }
        .buttonStyle(SecondaryButtonStyle())
        if let url = ApplyLinkButton<Text>.applyURL(job.applyURL) {
            Button {
                postingURL = url
            } label: {
                Label("View full posting", systemImage: "safari")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppTheme.accent)
            }
            .frame(minHeight: 44)
        }
    }
}

/// Paste the requirements from the full posting.
struct PasteRequirementsSheet: View {
    let onSubmit: (String) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Paste the skills, tools and qualifications from the job posting. Your resume is tailored to these.")
                            .font(.subheadline)
                            .foregroundColor(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        ZStack(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("e.g. Python, SQL, data structures, B.Tech in CS (2025/2026)…")
                                    .font(.body)
                                    .foregroundColor(AppTheme.textTertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $text)
                                .font(.body)
                                .foregroundColor(AppTheme.textPrimary)
                                .tint(AppTheme.accent)
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 200)
                                .focused($focused)
                                .accessibilityLabel("Job requirements")
                                .onChange(of: text) { _, newValue in
                                    if newValue.count > OptimizeResumeViewModel.maxPastedCharacters {
                                        text = String(newValue.prefix(OptimizeResumeViewModel.maxPastedCharacters))
                                    }
                                }
                        }
                        .card(padding: 12, cornerRadius: 14)

                        HStack {
                            PasteButton(payloadType: String.self) { strings in
                                if let pasted = strings.first { text = pasted }
                            }
                            .tint(AppTheme.accent)
                            Spacer()
                            Text("\(text.count)/\(OptimizeResumeViewModel.maxPastedCharacters)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundColor(AppTheme.textSecondary)
                        }

                        Button("Optimize with these requirements") {
                            onSubmit(trimmed)
                            dismiss()
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(trimmed.count < 20)
                        .opacity(trimmed.count < 20 ? 0.5 : 1)
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Job requirements")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(AppTheme.accent)
                }
            }
            .onAppear { focused = true }
        }
    }
}

// MARK: Compact Score Header

/// Before → after ring with the delta badge, small enough to leave room
/// for the resume preview.
struct CompactScoreHeader: View {

    let before: AnalysisScore
    /// nil while the rewrite is running
    let after: AnalysisScore?
    var onReveal: () -> Void = {}

    @ScaledMetric(relativeTo: .title) private var ringSize: CGFloat = 84
    @Environment(\.dynamicTypeSize) private var typeSize

    private var delta: Int { (after?.total ?? before.total) - before.total }

    /// Side by side normally; stacked at accessibility text sizes
    private var outerLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(spacing: 16))
    }

    private var scoreRowLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        OptimizeCard {
            outerLayout {
                DarkMatchRing(
                    score: after?.total ?? before.total,
                    size: min(ringSize, 120),
                    lineWidth: 8,
                    from: after == nil ? nil : before.total,
                    onReveal: after == nil ? nil : onReveal
                )
                .id(after == nil ? "before" : "after")

                VStack(alignment: .leading, spacing: 6) {
                    Text(after == nil ? "DETAILED SCORE" : "DETAILED SCORE FOR THIS JOB")
                        .sectionLabelStyle()
                    if after != nil {
                        scoreRowLayout {
                            Text("\(before.total) → \(after?.total ?? before.total)")
                                .font(.title2.bold())
                                .monospacedDigit()
                                .foregroundColor(AppTheme.textPrimary)
                                .fixedSize()
                            deltaBadge
                        }
                        if let after {
                            Text("Keyword match \(before.breakdown.keywordEvidence)% → \(after.breakdown.keywordEvidence)%")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(after.breakdown.keywordEvidence > before.breakdown.keywordEvidence ? AppTheme.success : AppTheme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text(celebration)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .font(.footnote.weight(delta >= 5 ? .semibold : .regular))
                            .foregroundColor(delta >= 5 ? AppTheme.textPrimary : AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Rewriting your bullets…")
                            .font(.footnote)
                            .foregroundColor(AppTheme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// Real gains are celebrated; no gain is said plainly (or positively for
    /// an already strong resume). Same scoring before and after.
    private var celebration: String {
        let afterTotal = after?.total ?? before.total
        if delta >= 5 { return "+\(delta) points, nice work! Scored the same way before and after." }
        if delta > 0 { return "+\(delta) point\(delta == 1 ? "" : "s"), scored the same way before and after." }
        if afterTotal >= 85 { return "Already a strong match for this job." }
        return "Scored the same way before and after."
    }

    private var deltaBadge: some View {
        let text = delta > 0 ? "+\(delta)" : delta == 0 ? "No change" : "\(delta)"
        return Text(text)
            .font(.footnote.weight(.bold))
            .foregroundColor(delta > 0 ? AppTheme.success : AppTheme.textSecondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(delta > 0 ? AppTheme.successSoft : AppTheme.surfaceMuted, in: Capsule())
            .fixedSize()
            .accessibilityLabel(delta > 0 ? "Up \(delta) points" : delta == 0 ? "No change" : "Down \(-delta) points")
    }
}

// MARK: Resume Preview

/// The actual one-page PDF, drawn page by page on white "paper".
struct ResumePreviewCard: View {

    let state: OptimizeResumeViewModel.PreviewState
    /// Free users: "Edit what's included" shows the Premium badge
    var editLocked = false
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onRetry: () -> Void

    var body: some View {
        OptimizeCard(title: "YOUR TAILORED RESUME", icon: "doc.richtext") {
            VStack(alignment: .leading, spacing: 12) {
                switch state {
                case .idle, .loading:
                    PaperSkeleton()
                case .failed(let message):
                    VStack(spacing: 10) {
                        Text(message)
                            .font(.subheadline)
                            .foregroundColor(AppTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Try again", action: onRetry)
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                case .ready(let rendered):
                    Button(action: onOpen) {
                        PDFPagesView(pdf: rendered.pdf)
                            .overlay(alignment: .bottomTrailing) {
                                Label("Tap to enlarge", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(AppTheme.onPaperBadge)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(AppTheme.paperBadge, in: Capsule())
                                    .padding(10)
                                    .accessibilityHidden(true)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the resume full screen")

                    ViewThatFits(in: .horizontal) {
                        HStack {
                            pageInfo(rendered)
                            Spacer()
                            editButton
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            pageInfo(rendered)
                            editButton
                        }
                    }
                }
            }
        }
    }

    private func pageInfo(_ rendered: RenderedResume) -> some View {
        Text("1 page · \(Self.points(rendered.layout.fontSize)) pt text")
            .font(.footnote)
            .foregroundColor(AppTheme.textSecondary)
    }

    private var editButton: some View {
        Button(action: onEdit) {
            HStack(spacing: 6) {
                Label("Edit what's included", systemImage: "slider.horizontal.3")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppTheme.accent)
                if editLocked { PremiumBadge() }
            }
        }
    }

    private static func points(_ size: Double) -> String {
        size == size.rounded() ? String(Int(size)) : String(format: "%.1f", size)
    }
}

/// Every page of the PDF as an image (the real PDF, so it matches the
/// download exactly). VoiceOver reads the PDF's own text.
struct PDFPagesView: View {

    let pdf: Data
    @State private var pages: [UIImage] = []
    @State private var text = ""

    var body: some View {
        VStack(spacing: 10) {
            if pages.isEmpty {
                PaperSkeleton()
            }
            ForEach(Array(pages.enumerated()), id: \.offset) { index, image in
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    // White paper in both themes (the PDF itself is black on white)
                    .background(AppTheme.paper)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )
                    .shadow(color: AppTheme.shadow, radius: 10, y: 3)
                    .overlay(alignment: .topTrailing) {
                        if pages.count > 1 {
                            Text("Page \(index + 1) of \(pages.count)")
                                .font(.caption2.weight(.semibold))
                                .padding(6)
                                .background(AppTheme.paperBadge, in: Capsule())
                                .foregroundColor(AppTheme.onPaperBadge)
                                .padding(8)
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of your tailored resume, \(pages.count) page\(pages.count == 1 ? "" : "s")")
        .accessibilityValue(text)
        .task(id: pdf) {
            guard let document = PDFDocument(data: pdf) else { return }
            text = document.string ?? ""
            let scale = UIScreen.main.scale
            var images: [UIImage] = []
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { continue }
                let bounds = page.bounds(for: .mediaBox)
                let width: CGFloat = 420 * scale
                let size = CGSize(width: width, height: width * bounds.height / max(bounds.width, 1))
                images.append(page.thumbnail(of: size, for: .mediaBox))
            }
            pages = images
        }
    }
}

private struct PaperSkeleton: View {
    @State private var shimmer = false
    @StateObject private var backend = BackendStatus.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A blank white page, like the PDF it stands in for, in both themes
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(AppTheme.paper)
            .opacity(shimmer ? 0.75 : 1)
            .aspectRatio(595.0 / 842.0, contentMode: .fit)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(AppTheme.border, lineWidth: 1)
            )
            .overlay {
                VStack(spacing: 8) {
                    ProgressView().tint(AppTheme.paperText)
                    Text(backend.isWaking ? "Getting things ready…" : "Preparing your one-page PDF…")
                        .font(.footnote)
                        .foregroundColor(AppTheme.paperText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { shimmer = true }
            }
    }
}

// MARK: Full-Screen PDF

struct FullScreenPDF: View {
    let pdf: Data
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PDFKitView(pdf: pdf)
                .ignoresSafeArea(edges: .bottom)
                .background(AppTheme.background)
                .navigationTitle("Resume preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(AppTheme.background, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .foregroundColor(AppTheme.accent)
                    }
                }
        }
    }
}

/// PDFKit's own viewer: pinch to zoom and scroll.
struct PDFKitView: UIViewRepresentable {
    let pdf: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(data: pdf)
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = UIColor(AppTheme.background)
        view.minScaleFactor = view.scaleFactorForSizeToFit
        view.maxScaleFactor = 5
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        view.minScaleFactor = view.scaleFactorForSizeToFit
    }
}

// MARK: What Changed

struct ChangeSummaryCard: View {

    let lines: [OptimizeResumeViewModel.ChangeLine]

    var body: some View {
        OptimizeCard(title: "WHAT CHANGED", icon: "sparkles", tint: AppTheme.teal) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: line.icon)
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(line.tone == .attention ? AppTheme.warning : AppTheme.teal)
                            .frame(width: 18)
                            .accessibilityHidden(true)
                        Text(line.text)
                            .font(.subheadline.weight(line.tone == .attention ? .semibold : .regular))
                            .foregroundColor(AppTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

// MARK: See Details

/// Collapsed by default; opens without animation when Reduce Motion is on.
struct CollapsibleDetails<Content: View>: View {

    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 14) {
            Button {
                if reduceMotion {
                    isExpanded.toggle()
                } else {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { isExpanded.toggle() }
                }
            } label: {
                HStack {
                    Text(isExpanded ? "Hide details" : "See details")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppTheme.textPrimary)
                    if !typeSize.isAccessibilitySize {
                        Text("score, keywords, bullets")
                            .font(.caption)
                            .foregroundColor(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundColor(AppTheme.textSecondary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .card(padding: 16, cornerRadius: 16)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpanded ? "Hide details" : "See details: score, keywords and bullets")
            .accessibilityAddTraits(isExpanded ? .isSelected : [])

            if isExpanded {
                content
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

// MARK: Edit What's Included

struct EditIncludedSheet: View {

    @ObservedObject var model: OptimizeResumeViewModel
    let outline: ResumeOutline
    let available: AvailableSections
    let isAutomatic: Bool

    @State private var choice: IncludeChoice
    @State private var message: String?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    init(model: OptimizeResumeViewModel, outline: ResumeOutline, layout: ResumeLayout) {
        self.model = model
        self.outline = outline
        self.available = layout.available
        self.isAutomatic = model.includeChoice == nil
        _choice = State(initialValue: IncludeChoice(layout.included))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Choose what goes on your one-page PDF. Anything you leave out stays in your saved resume.")
                            .font(.footnote)
                            .foregroundColor(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if !outline.experience.isEmpty {
                            OptimizeCard(title: "EXPERIENCE", icon: "briefcase.fill") {
                                ForEach(Array(outline.experience.enumerated()), id: \.offset) { index, job in
                                    toggleRow(
                                        title: [job.title, job.company].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "),
                                        note: index == 0 ? "Most recent, always included" : nil,
                                        isOn: index == 0 ? .constant(true) : binding(for: index, in: \.experience)
                                    )
                                    .disabled(index == 0)
                                }
                            }
                        }

                        if !outline.projects.isEmpty {
                            OptimizeCard(title: "PROJECTS", icon: "hammer.fill") {
                                ForEach(Array(outline.projects.enumerated()), id: \.offset) { index, project in
                                    toggleRow(title: project.title ?? "Project", note: project.tech,
                                              isOn: binding(for: index, in: \.projects))
                                }
                            }
                        }

                        if available.certifications || available.achievements || available.coursework {
                            OptimizeCard(title: "OPTIONAL SECTIONS", icon: "list.bullet.rectangle") {
                                if available.coursework {
                                    toggleRow(title: "Relevant coursework", note: nil, isOn: $choice.coursework)
                                }
                                if available.certifications {
                                    toggleRow(title: "Certifications", note: nil, isOn: $choice.certifications)
                                }
                                if available.achievements {
                                    toggleRow(title: "Achievements", note: nil, isOn: $choice.achievements)
                                }
                            }
                        }

                        if let message {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(AppTheme.warning)
                                    .accessibilityHidden(true)
                                Text(message)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(AppTheme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(12)
                            .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        Button {
                            regenerate()
                        } label: {
                            HStack {
                                if isWorking { ProgressView().tint(AppTheme.onAccent) }
                                Text(isWorking ? "Regenerating…" : "Regenerate PDF")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isWorking)

                        if !isAutomatic {
                            Button("Use automatic fit") {
                                model.resetIncludes()
                                dismiss()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(AppTheme.accent)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Edit what's included")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(AppTheme.accent)
                }
            }
        }
    }

    private func binding(for index: Int, in keyPath: WritableKeyPath<IncludeChoice, Set<Int>>) -> Binding<Bool> {
        Binding(
            get: { choice[keyPath: keyPath].contains(index) },
            set: { on in
                if on { choice[keyPath: keyPath].insert(index) } else { choice[keyPath: keyPath].remove(index) }
                message = nil
            }
        )
    }

    private func toggleRow(title: String, note: String?, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? "Untitled" : title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppTheme.textPrimary)
                if let note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundColor(AppTheme.textSecondary)
                }
            }
        }
        .tint(AppTheme.accent)
        .padding(.vertical, 2)
    }

    private func regenerate() {
        isWorking = true
        message = nil
        let choice = choice
        Task {
            let problem = await model.apply(choice)
            isWorking = false
            if let problem {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                message = problem
            } else {
                dismiss()
            }
        }
    }
}
