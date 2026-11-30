import SwiftUI

// MARK: - Tracker Detail View

struct TrackerDetailView: View {

    let jobId: UUID

    @EnvironmentObject private var tracker: TrackerStore
    @Environment(\.dismiss) private var dismiss

    @State private var notes = ""
    @State private var didLoadNotes = false
    @State private var events: [ApplicationEventRecord]?
    @State private var confirmRemove: Job?
    @FocusState private var notesFocused: Bool
    /// Status buttons: two per row normally, one per row at the largest text sizes
    @ScaledMetric(relativeTo: .subheadline) private var statusMinWidth: CGFloat = 110

    private var item: TrackedApplication? { tracker.item(for: jobId) }

    var body: some View {
        ZStack {
            AppBackground()

            if let item {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        headerCard(item)
                        statusCard(item)
                        notesCard
                        actions(item)
                        historyCard(item)
                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                }
                .scrollDismissesKeyboard(.interactively)
            } else {
                // Removed (here or on another device)
                DarkEmptyView(
                    icon: "tray",
                    title: "Not in your tracker",
                    message: "This job was removed from your tracker.",
                    actionTitle: "Back",
                    action: { dismiss() }
                )
                .padding(.horizontal, 16)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.background, for: .navigationBar)
        // A plain title, drawn by iOS: a SwiftUI title view in the bar could be built
        // without the app's environment objects during a push and crash
        .navigationTitle("Application")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { notesFocused = false }
            }
        }
        .removeTrackedJobDialog(job: $confirmRemove)
        .onAppear {
            guard !didLoadNotes, let item else { return }
            notes = item.notes
            didLoadNotes = true
        }
        .onChange(of: notes) { _, newValue in
            guard didLoadNotes else { return }
            tracker.setNotes(newValue, for: jobId)
        }
        // Refetch once a status change has reached the server
        .task(id: "\(item?.status.rawValue ?? "")-\(item?.isPendingSync ?? true)") {
            guard item?.isPendingSync == false else { return }
            events = await tracker.events(for: jobId)
        }
    }

    // MARK: Header

    private func headerCard(_ item: TrackedApplication) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(item.snapshot.title)
                    .font(.title3.bold())
                    .foregroundColor(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let score = item.snapshot.matchScore {
                    DarkMatchRing(score: score)
                }
            }

            Text(item.snapshot.company)
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)

            if !item.snapshot.location.isEmpty {
                Text(item.snapshot.location)
                    .font(.footnote)
                    .foregroundColor(AppTheme.textTertiary)
            }

            ChipFlowLayout(spacing: 8) {
                StatusBadge(status: item.status)
                Text(datesText(item))
                    .font(.caption)
                    .foregroundColor(AppTheme.textSecondary)
                    .padding(.vertical, 4)
            }
            .padding(.top, 6)
        }
        .glassCard()
    }

    private func datesText(_ item: TrackedApplication) -> String {
        var parts = ["Saved \(item.savedAt.formatted(.dateTime.day().month(.abbreviated)))"]
        if let appliedAt = item.appliedAt {
            parts.append("Applied \(appliedAt.formatted(.dateTime.day().month(.abbreviated)))")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Status

    private func statusCard(_ item: TrackedApplication) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("STATUS")

            LazyVGrid(columns: [GridItem(.adaptive(minimum: statusMinWidth), spacing: 8)], spacing: 8) {
                ForEach(ApplicationStatus.allCases, id: \.self) { status in
                    let isSelected = status == item.status
                    Button {
                        guard !isSelected else { return }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            tracker.setStatus(status, for: jobId)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: status.icon)
                                .font(.caption.weight(.semibold))
                            Text(status.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundColor(isSelected ? AppTheme.onSolid : status.color)
                        .background(
                            isSelected ? status.solidColor : status.softColor,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .glassCard()
    }

    // MARK: Notes

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("NOTES")

            ZStack(alignment: .topLeading) {
                if notes.isEmpty {
                    Text("Recruiter name, interview dates, follow-ups…")
                        .font(.subheadline)
                        .foregroundColor(AppTheme.textTertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $notes)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textPrimary)
                    .tint(AppTheme.accent)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 110)
                    .focused($notesFocused)
                    .accessibilityLabel("Notes")
            }

            Text("Saved automatically")
                .font(.caption)
                .foregroundColor(AppTheme.textTertiary)
        }
        .glassCard()
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ item: TrackedApplication) -> some View {
        VStack(spacing: 10) {
            ApplyLinkButton(job: item.job, source: .trackerDetail) {
                actionLabel("Apply / View Posting", icon: "arrow.up.right.square.fill", prominent: true)
            }

            NavigationLink(destination: JobDetailView(job: item.job)) {
                actionLabel("View Job Details", icon: "doc.text.magnifyingglass", prominent: false)
            }

            Button {
                if item.status == .saved {
                    tracker.remove(jobId)
                    dismiss()
                } else {
                    confirmRemove = item.job
                }
            } label: {
                Text("Remove from Tracker")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .foregroundColor(AppTheme.danger)
                    .background(AppTheme.dangerSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func actionLabel(_ title: String, icon: String, prominent: Bool) -> some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundColor(prominent ? AppTheme.onAccent : AppTheme.textPrimary)
            .background(prominent ? AppTheme.accent : AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(prominent ? .clear : AppTheme.border, lineWidth: 1)
            )
    }

    // MARK: History

    @ViewBuilder
    private func historyCard(_ item: TrackedApplication) -> some View {
        if let events, !events.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("HISTORY")

                ForEach(events) { event in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(event.toStatus.color)
                            .frame(width: 8, height: 8)
                        Text(historyText(event))
                            .font(.subheadline)
                            .foregroundColor(AppTheme.textPrimary)
                        Spacer()
                        Text(event.changedAt.formatted(.dateTime.day().month(.abbreviated)))
                            .font(.caption)
                            .foregroundColor(AppTheme.textSecondary)
                    }
                }
            }
            .glassCard()
        }
    }

    private func historyText(_ event: ApplicationEventRecord) -> String {
        guard let from = event.fromStatus else { return "Added as \(event.toStatus.title)" }
        return "\(from.title) → \(event.toStatus.title)"
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .sectionLabelStyle()
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Card

private extension View {
    func glassCard() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 18, cornerRadius: 18)
    }
}
