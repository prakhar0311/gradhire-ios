import SwiftUI
import StoreKit

// MARK: - Premium Badge

/// Marks a locked feature: visible, never hidden, so users know what
/// Premium adds.
struct PremiumBadge: View {

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "lock.fill")
                .font(.system(size: 9, weight: .bold))
            Text("Premium")
                .font(.caption2.weight(.bold))
        }
        .foregroundColor(AppTheme.accent)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(AppTheme.accentSoft, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Premium feature")
    }
}

// MARK: - Usage Line

/// "3 of 5 free optimizations left this month", near the Optimize button
/// and on the dashboard.
struct OptimizationUsageLine: View {

    @ObservedObject private var store = SubscriptionStore.shared

    var body: some View {
        if let line = store.usageLine {
            HStack(spacing: 6) {
                Image(systemName: store.isPremium ? "infinity" : "sparkles")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(tint)
                    .accessibilityHidden(true)
                Text(line)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var tint: Color {
        if store.isPremium { return AppTheme.accent }
        if let left = store.freeOptimizationsLeft, left == 0 { return AppTheme.warning }
        if !store.isSignedIn, !store.guestHasOptimizationLeft { return AppTheme.warning }
        return AppTheme.textSecondary
    }
}

// MARK: - Dashboard: Plan Card

/// Signed-in users: this month's optimizations, and (free users who've
/// uploaded a resume and seen matches) the way to Premium.
struct PlanCard: View {

    /// The user has a resume and has seen matches: only then is Premium offered
    let canOffer: Bool

    @ObservedObject private var store = SubscriptionStore.shared

    var body: some View {
        if store.isSignedIn, store.status != nil {
            DashboardCard(title: store.isPremium ? "PREMIUM" : "YOUR PLAN") {
                if store.isPremium {
                    HStack(spacing: 10) {
                        Image(systemName: "crown.fill")
                            .foregroundColor(AppTheme.accent)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Unlimited optimizations")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(AppTheme.textPrimary)
                            if let line = store.planDateLine {
                                Text(line)
                                    .font(.caption)
                                    .foregroundColor(AppTheme.textSecondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        if let usage = store.status?.usage {
                            Text("\(usage.remaining) of \(usage.optimizationsLimit) free optimizations left this month")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(AppTheme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            ProgressView(value: Double(usage.optimizationsLimit - usage.remaining),
                                         total: Double(max(usage.optimizationsLimit, 1)))
                                .tint(usage.remaining == 0 ? AppTheme.warning : AppTheme.accent)
                                .accessibilityHidden(true)
                            Text("Resets on \(store.resetDateText).")
                                .font(.caption)
                                .foregroundColor(AppTheme.textSecondary)
                        }
                        if canOffer {
                            Button {
                                store.showPaywall(.dashboard)
                            } label: {
                                Label("Upgrade to Premium", systemImage: "crown.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                            .padding(.top, 2)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Grace Notice

/// Once, for accounts from before Premium: what stays free, what Premium
/// adds, and their free week. A card on Home, never a pop-up at launch.
struct GraceNoticeCard: View {

    @ObservedObject private var store = SubscriptionStore.shared

    var body: some View {
        if store.showsGraceNotice {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "gift.fill")
                        .font(.title3)
                        .foregroundColor(AppTheme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("A week of Premium, on us")
                            .font(.headline)
                            .foregroundColor(AppTheme.textPrimary)
                        Text(bodyText)
                            .font(.subheadline)
                            .foregroundColor(AppTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button {
                        withAnimation { store.graceNoticeSeen() }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundColor(AppTheme.textSecondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Dismiss")
                }
                Button("See what's in Premium") {
                    store.graceNoticeSeen()
                    store.showPaywall(.graceNotice)
                }
                .buttonStyle(SecondaryButtonStyle(fullWidth: true))
            }
            .card(padding: 16, cornerRadius: 18)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private var bodyText: String {
        let ends = store.status?.grace?.endsAt.map { " until \(SubscriptionStore.dayMonth($0))" } ?? ""
        let free = store.limits("free")
        return "Thanks for being an early GradHire user: everything is unlocked\(ends). "
            + "After that, job search, matches, the tracker and your dashboard stay free, with "
            + "\(free?.optimizations ?? 5) resume optimizations a month. Premium adds unlimited optimizations, "
            + "the skills checklist, PDF editing and skill gap insights."
    }
}

// MARK: - Skills Checklist

/// "Do you have these skills?": the job's missing skills; the ones the user
/// confirms are added and the resume is scored again (Premium).
struct SkillsChecklistCard: View {

    let skills: [MissingSkill]
    let isWorking: Bool
    let errorMessage: String?
    let onConfirm: ([String]) -> Void

    @ObservedObject private var store = SubscriptionStore.shared
    @State private var selected: Set<String> = []
    @Environment(\.dynamicTypeSize) private var typeSize

    private var intro: some View {
        Text("Tick the ones you really have. We'll add only those and score your resume again.")
            .font(.footnote)
            .foregroundColor(AppTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        OptimizeCard(title: "DO YOU HAVE THESE SKILLS?", icon: "checklist.checked", tint: AppTheme.accent) {
            VStack(alignment: .leading, spacing: 12) {
                if store.isPremium {
                    intro
                } else if typeSize.isAccessibilitySize {
                    PremiumBadge()
                    intro
                } else {
                    HStack(alignment: .top) {
                        intro
                        Spacer(minLength: 6)
                        PremiumBadge()
                    }
                }

                ChipFlowLayout(spacing: 8) {
                    ForEach(skills.prefix(10)) { skill in
                        let isOn = selected.contains(skill.name)
                        Button {
                            guard store.isPremium else { return store.featureTapped(.skillsChecklist) }
                            UISelectionFeedbackGenerator().selectionChanged()
                            if isOn { selected.remove(skill.name) } else { selected.insert(skill.name) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .font(.caption)
                                Text(skill.name)
                                    .font(.footnote.weight(.semibold))
                                    .lineLimit(2)
                                if skill.required {
                                    Text("Required")
                                        .font(.caption2)
                                        .foregroundColor(AppTheme.textSecondary)
                                }
                            }
                            .foregroundColor(isOn ? AppTheme.accent : AppTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(isOn ? AppTheme.accentSoft : AppTheme.surfaceMuted, in: Capsule())
                            .overlay(Capsule().stroke(isOn ? AppTheme.accent : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(isWorking)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundColor(AppTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    guard store.isPremium else { return store.featureTapped(.skillsChecklist) }
                    onConfirm(skills.map(\.name).filter(selected.contains))
                } label: {
                    HStack(spacing: 8) {
                        if isWorking { ProgressView().tint(AppTheme.accent) }
                        Text(isWorking ? "Updating your score…" : "Add to my resume and re-score")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                .disabled(isWorking || (store.isPremium && selected.isEmpty))
            }
        }
    }
}

// MARK: - Locked Skill Gaps (dashboard)

/// Free users see that skill gap insights exist, behind the badge.
struct LockedSkillGapCard: View {

    @ObservedObject private var store = SubscriptionStore.shared

    var body: some View {
        Button {
            store.featureTapped(.skillGaps)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("SKILL GAPS")
                        .sectionLabelStyle()
                    Spacer()
                    PremiumBadge()
                }
                ForEach(0..<3, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 5) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(AppTheme.surfaceMuted)
                            .frame(width: [110, 80, 130][index], height: 12)
                        Capsule()
                            .fill(AppTheme.surfaceMuted)
                            .frame(height: 6)
                            .overlay(alignment: .leading) {
                                Capsule().fill(AppTheme.accent.opacity(0.35))
                                    .frame(width: [180, 120, 90][index])
                            }
                    }
                }
                .accessibilityHidden(true)
                Text("See which skills your matched jobs ask for most.")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppTheme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 16, cornerRadius: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Skill gaps, a Premium feature. See which skills your matched jobs ask for most.")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Account: Plan

/// Current plan, renewal or end date, Manage subscription and Restore.
struct AccountPlanSection: View {

    @ObservedObject private var store = SubscriptionStore.shared
    @State private var showsManage = false
    /// Account is a sheet: it closes before the paywall opens
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: store.isPremium ? "crown.fill" : "person.fill")
                    .foregroundColor(AppTheme.accent)
                    .frame(width: 40, height: 40)
                    .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(planTitle)
                        .font(.headline)
                        .foregroundColor(AppTheme.textPrimary)
                    Text(planDetail)
                        .font(.footnote)
                        .foregroundColor(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if !store.isPremium || store.isInGrace {
                Button {
                    dismiss()
                    Task {
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        store.showPaywall(.account)
                    }
                } label: {
                    Label(store.isInGrace ? "Keep Premium" : "Upgrade to Premium", systemImage: "crown.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
            }

            HStack(spacing: 18) {
                if store.store.premium || store.status?.subscription?.active == true {
                    Button("Manage subscription") { showsManage = true }
                }
                Button {
                    Task { await store.restore() }
                } label: {
                    HStack(spacing: 6) {
                        if store.busy == .restoring { ProgressView().controlSize(.small) }
                        Text(store.busy == .restoring ? "Restoring…" : "Restore Purchases")
                    }
                }
                .disabled(store.busy != nil)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(AppTheme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16, cornerRadius: 18)
        .manageSubscriptionsSheet(isPresented: $showsManage)
        .alert(item: $store.alert) { alert in
            storeAlert(alert, store: store)
        }
        .onChange(of: showsManage) { _, showing in
            // Changes made there come back through RevenueCat; refresh anyway
            if !showing { store.refresh() }
        }
    }

    private var planTitle: String {
        if store.isInGrace { return "Premium (free week)" }
        return store.isPremium ? "Premium" : "Free plan"
    }

    private var planDetail: String {
        if let line = store.planDateLine { return line }
        if store.isPremium { return "Unlimited optimizations" }
        return store.usageLine ?? "\(store.freeOptimizations) optimizations a month"
    }
}

// MARK: - Store Alerts

/// A purchase or restore result; a failed restore offers Retry.
func storeAlert(_ alert: SubscriptionStore.Alert, store: SubscriptionStore, onClose: @escaping () -> Void = {}) -> Alert {
    guard alert.offersRetry else {
        return Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("OK"), action: onClose))
    }
    return Alert(
        title: Text(alert.title),
        message: Text(alert.message),
        primaryButton: .default(Text("Retry")) { Task { await store.restore() } },
        secondaryButton: .cancel(onClose)
    )
}

// MARK: - Optimize: Limit Card

/// Shown instead of a result when the plan's limit is reached (free users,
/// Premium fair use, or a guest's one optimization this month).
struct OptimizeLimitCard: View {

    let icon: String
    let title: String
    let message: String
    let buttonTitle: String?
    let action: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(AppTheme.accent)
                .frame(width: 56, height: 56)
                .background(AppTheme.accentSoft, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundColor(AppTheme.textPrimary)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let buttonTitle {
                Button(buttonTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .card(padding: 20, cornerRadius: 18)
    }
}
