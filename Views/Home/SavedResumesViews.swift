import SwiftUI
import QuickLook

// MARK: - Saved Resumes (Home section)

/// "Your saved resumes" on the dashboard: the newest three resumes with
/// their tailored versions, which one is active, and usage against the limit.
struct SavedResumesSection: View {

    @EnvironmentObject private var resumeManager: ResumeManager
    @EnvironmentObject private var router: AppRouter
    @StateObject private var viewModel = SavedResumesViewModel()
    @State private var showsAll = false

    private static let shownGroups = 3

    var body: some View {
        let groups = resumeManager.resumeGroups

        DashboardCard(
            title: "YOUR SAVED RESUMES",
            actionTitle: groups.count > Self.shownGroups ? "See all" : nil,
            onAction: { showsAll = true }
        ) {
            if resumeManager.savedResumes.isEmpty {
                emptyContent
            } else {
                SavedResumesUsage()

                VStack(spacing: 4) {
                    ForEach(Array(groups.prefix(Self.shownGroups))) { group in
                        SavedResumeGroupRows(group: group, viewModel: viewModel)
                    }
                }

                if let message = viewModel.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundColor(AppTheme.danger)
                }
            }
        }
        .savedResumeActions(viewModel)
        .navigationDestination(isPresented: $showsAll) {
            SavedResumesListView()
        }
    }

    @ViewBuilder
    private var emptyContent: some View {
        switch resumeManager.accountStatus {
        case .idle, .loading:
            SkeletonLines(count: 2)
        case .failed:
            RetryLine(text: "Couldn't load your resumes.") { resumeManager.refreshAccount() }
        case .loaded:
            VStack(alignment: .leading, spacing: 10) {
                EmptyLine(icon: "tray", text: "No saved resumes yet")
                DashboardButton(title: "Upload resume", icon: "arrow.up.doc.fill", prominent: true) {
                    router.show(.resume)
                }
            }
        }
    }
}

// MARK: - Full List

struct SavedResumesListView: View {

    /// Shown in a sheet (from the limit message) rather than pushed.
    var isSheet = false

    @EnvironmentObject private var resumeManager: ResumeManager
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = SavedResumesViewModel()

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if resumeManager.savedResumes.isEmpty {
                        DashboardCard {
                            VStack(alignment: .leading, spacing: 10) {
                                EmptyLine(icon: "tray", text: "No saved resumes yet")
                                uploadButton
                            }
                        }
                    } else {
                        SavedResumesUsage()
                            .padding(.horizontal, 4)

                        ForEach(resumeManager.resumeGroups) { group in
                            DashboardCard {
                                SavedResumeGroupRows(group: group, viewModel: viewModel)
                            }
                        }

                        if let message = viewModel.errorMessage {
                            Text(message)
                                .font(.footnote)
                                .foregroundColor(AppTheme.danger)
                                .padding(.horizontal, 4)
                        }

                        if !resumeManager.isAtOriginalLimit {
                            uploadButton
                        }
                    }
                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            .refreshable { await resumeManager.reloadAccount() }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.background, for: .navigationBar)
        // A plain title, drawn by iOS: a SwiftUI title view in the bar could be built
        // without the app's environment objects during a push and crash
        .navigationTitle("Saved Resumes")
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(AppTheme.accent)
                }
            }
        }
        .savedResumeActions(viewModel)
    }

    private var uploadButton: some View {
        DashboardButton(title: "Upload a resume", icon: "arrow.up.doc.fill", prominent: true) {
            if isSheet { dismiss() }
            router.show(.resume)
        }
    }
}

// MARK: - Usage

/// "2 of 3 resumes saved · 4 of 10 tailored versions"
struct SavedResumesUsage: View {

    @EnvironmentObject private var resumeManager: ResumeManager

    var body: some View {
        let limits = resumeManager.limits
        Text("\(resumeManager.originalCount) of \(limits.maxOriginals) resumes saved · \(resumeManager.versionCount) of \(limits.maxVersions) tailored versions")
            .font(.caption.weight(.semibold))
            .foregroundColor(resumeManager.isAtOriginalLimit ? AppTheme.warning : AppTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Group Rows

/// An original with its versions indented under it.
struct SavedResumeGroupRows: View {

    let group: SavedResumeGroup
    @ObservedObject var viewModel: SavedResumesViewModel

    var body: some View {
        VStack(spacing: 2) {
            if let original = group.original {
                SavedResumeRow(resume: original, viewModel: viewModel)
            }
            ForEach(group.versions) { version in
                SavedResumeRow(resume: version, viewModel: viewModel)
                    .padding(.leading, group.original == nil ? 0 : 22)
            }
        }
    }
}

// MARK: - Row

struct SavedResumeRow: View {

    let resume: SavedResume
    @ObservedObject var viewModel: SavedResumesViewModel

    @EnvironmentObject private var resumeManager: ResumeManager

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isActive: Bool { resume.id == resumeManager.activeResumeId }
    private var isBusy: Bool { viewModel.busyId == resume.id }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.view(resume, using: resumeManager)
            } label: {
                HStack(spacing: 12) {
                    icon
                    details
                    trailing
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the resume")

            actionsMenu
        }
        .padding(.vertical, 6)
    }

    private var icon: some View {
        let size: CGFloat = resume.isVersion ? 30 : 36
        return Image(systemName: resume.isVersion ? "wand.and.stars" : "doc.text.fill")
            .font(resume.isVersion ? .footnote : .subheadline)
            .foregroundColor(resume.isVersion ? AppTheme.accent : AppTheme.teal)
            .frame(width: size, height: size)
            .background(
                resume.isVersion ? AppTheme.accentSoft : AppTheme.tealSoft,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .accessibilityHidden(true)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(resume.displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppTheme.textPrimary)
                .lineLimit(typeSize.isAccessibilitySize ? 5 : 2)
            ChipFlowLayout(spacing: 6) {
                Text("\(resume.typeLabel) · \(resume.createdAt.formatted(.dateTime.day().month(.abbreviated).year()))")
                    .font(.caption)
                    .foregroundColor(AppTheme.textSecondary)
                if isActive {
                    Text("ACTIVE")
                        .font(.caption2.weight(.bold))
                        .tracking(0.5)
                        .foregroundColor(AppTheme.success)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(AppTheme.successSoft, in: Capsule())
                        .fixedSize()
                        .accessibilityLabel("Active, used for matching")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
    }

    @ViewBuilder
    private var trailing: some View {
        if isBusy {
            ProgressView()
                .tint(AppTheme.accent)
                .frame(width: 32, height: 32)
        } else if !resume.isVersion, !typeSize.isAccessibilitySize, let score = resume.readinessScore {
            // Originals only: a tailored version's score is for one job
            DarkMatchRing(score: score, size: 32, lineWidth: 3)
                .accessibilityLabel("Readiness \(score)")
        }
    }

    private var actionsMenu: some View {
        Menu {
            Button {
                viewModel.view(resume, using: resumeManager)
            } label: {
                Label("View", systemImage: "doc.text.magnifyingglass")
            }
            if !isActive {
                Button {
                    viewModel.setActive(resume, using: resumeManager)
                } label: {
                    Label("Set as active", systemImage: "checkmark.circle")
                }
            }
            Button {
                viewModel.startRename(resume)
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                viewModel.share(resume, using: resumeManager)
            } label: {
                Label(resume.hasFile ? "Share / Download" : "Share (no PDF saved)", systemImage: "square.and.arrow.up")
            }
            .disabled(!resume.hasFile)
            Divider()
            Button(role: .destructive) {
                viewModel.deleting = resume
            } label: {
                Label("Delete", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundColor(AppTheme.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(isBusy)
        .accessibilityLabel("Actions for \(resume.displayTitle)")
    }
}

// MARK: - Actions (preview, share, rename, delete)

private struct SavedResumeActions: ViewModifier {

    @ObservedObject var viewModel: SavedResumesViewModel
    @EnvironmentObject private var resumeManager: ResumeManager

    func body(content: Content) -> some View {
        content
            .quickLookPreview($viewModel.previewURL)
            .onChange(of: viewModel.previewURL) { _, url in
                if url == nil { viewModel.removeTemporaryFiles() }
            }
            .sheet(item: $viewModel.shareURL, onDismiss: viewModel.removeTemporaryFiles) { url in
                ShareSheet(items: [url])
            }
            .sheet(item: $viewModel.textPreview) { preview in
                ResumeTextPreview(preview: preview)
            }
            .alert(
                "Rename resume",
                isPresented: Binding(
                    get: { viewModel.renaming != nil },
                    set: { if !$0 { viewModel.renaming = nil } }
                )
            ) {
                TextField("Name", text: $viewModel.renameText)
                Button("Save") { viewModel.commitRename(using: resumeManager) }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "Delete \u{201C}\(viewModel.deleting?.displayTitle ?? "")\u{201D}?",
                isPresented: Binding(
                    get: { viewModel.deleting != nil },
                    set: { if !$0 { viewModel.deleting = nil } }
                ),
                titleVisibility: .visible,
                presenting: viewModel.deleting
            ) { _ in
                Button("Delete", role: .destructive) { viewModel.confirmDelete(using: resumeManager) }
                Button("Cancel", role: .cancel) {}
            } message: { resume in
                Text(viewModel.deleteMessage(for: resume, in: resumeManager))
            }
    }
}

extension View {
    func savedResumeActions(_ viewModel: SavedResumesViewModel) -> some View {
        modifier(SavedResumeActions(viewModel: viewModel))
    }
}

// MARK: - Text Preview

/// For tailored versions saved before they had a PDF.
private struct ResumeTextPreview: View {

    let preview: SavedResumesViewModel.TextPreview
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    Text(preview.text)
                        .font(.subheadline)
                        .foregroundColor(AppTheme.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
            }
            .navigationTitle(preview.title)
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

// MARK: - Limit Sheet

/// "You can save up to 3 resumes. Delete one to save a new one."
struct ResumeLimitSheet: View {

    let prompt: AppSession.ResumeLimitPrompt

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var resumeManager: ResumeManager
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = SubscriptionStore.shared

    private var message: String {
        switch prompt {
        case .originals:
            return "You can save up to \(resumeManager.limits.maxOriginals) resumes. Delete one to save a new one."
        case .versions:
            return "You can save up to \(resumeManager.limits.maxVersions) tailored versions. Delete one to save a new one."
        }
    }

    var body: some View {
        ZStack {
            AppTheme.surface.ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "tray.full.fill")
                    .font(.title2)
                    .foregroundColor(AppTheme.warning)
                    .frame(width: 60, height: 60)
                    .background(AppTheme.warningSoft, in: Circle())
                    .accessibilityHidden(true)

                Text("Your saved resumes are full")
                    .font(.title3.bold())
                    .foregroundColor(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)

                Text(message)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                DashboardButton(title: "Manage saved resumes", icon: "tray.full", prominent: true) {
                    session.manageSavedResumes()
                }
                .padding(.top, 4)

                if store.isSignedIn, !store.isPremium {
                    Button {
                        dismiss()
                        Task {
                            // Let this sheet close before the paywall opens
                            try? await Task.sleep(nanoseconds: 450_000_000)
                            store.featureTapped(.savedResumes)
                        }
                    } label: {
                        Label("Save more with Premium", systemImage: "crown.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(AppTheme.accent)
                            .frame(minHeight: 44)
                    }
                }

                Button("Not now") { dismiss() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppTheme.textSecondary)
                    .frame(minHeight: 44)
            }
            .padding(24)
        }
    }
}
