import SwiftUI

// MARK: - Paywall

/// GradHire Premium: why (the feature that opened it), what's included,
/// the plans with StoreKit's own prices, and the terms Apple requires next
/// to the subscribe button.
struct PaywallView: View {

    let feature: PremiumFeature

    @ObservedObject private var store = SubscriptionStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var selectedId: String?
    @State private var purchased = false

    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// PRIVACY_POLICY_URL in Config/App.xcconfig (Info.plist); the link is
    /// hidden until it's set
    static let privacyURL: URL? = {
        let value = (Bundle.main.object(forInfoDictionaryKey: "PRIVACY_POLICY_URL") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        guard value.hasPrefix("https://") else { return nil }
        return URL(string: value)
    }()

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        header
                        benefits
                        plansSection
                        footer
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                }
            }
            .safeAreaInset(edge: .bottom) { subscribeBar }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(AppTheme.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(AppTheme.surfaceMuted, in: Circle())
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
        .task {
            Telemetry.log(.paywallViewed(source: feature))
            await store.loadPlans()
            if selectedId == nil { selectedId = defaultPlan?.id }
        }
        .onChange(of: store.isPremium) { _, premium in
            // A restore confirms first; the paywall closes with that alert
            if premium { purchased = true; if store.busy != .restoring { dismiss() } }
        }
        .onDisappear {
            if !purchased && !store.isPremium { Telemetry.log(.paywallDismissed(source: feature)) }
        }
        .alert(item: $store.alert) { alert in
            storeAlert(alert, store: store) { if store.isPremium { dismiss() } }
        }
        .interactiveDismissDisabled(store.busy != nil)
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(AppTheme.brandGradient)
                    .frame(width: 64, height: 64)
                Image(systemName: "crown.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundColor(AppTheme.onBrand)
            }
            .accessibilityHidden(true)

            Text("GradHire Premium")
                .font(.title.bold())
                .foregroundColor(AppTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Text(store.message(for: feature))
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    // MARK: Benefits (the Premium column of the plan)

    private var benefits: some View {
        let premium = store.limits("premium")
        let rows: [(String, String)] = [
            ("sparkles", "Unlimited resume optimizations"),
            ("checklist.checked", "\u{201C}Do you have these skills?\u{201D} checklist with re-scoring"),
            ("slider.horizontal.3", "Edit what's included on your one-page PDF"),
            ("chart.bar.xaxis", "Skill gap insights across your matches"),
            ("tray.full", "Save \(premium?.maxOriginals ?? 4) resumes and \(premium?.maxVersions ?? 10) tailored versions"),
        ]
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(rows, id: \.1) { icon, text in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppTheme.accent)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    Text(text)
                        .font(.subheadline)
                        .foregroundColor(AppTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
            Text("Job search, matches, the tracker and your dashboard stay free.")
                .font(.footnote)
                .foregroundColor(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18, cornerRadius: 18)
    }

    // MARK: Plans

    @ViewBuilder
    private var plansSection: some View {
        switch store.plansState {
        case .idle, .loading:
            VStack(spacing: 10) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppTheme.surfaceMuted)
                        .frame(height: 76)
                }
            }
            .accessibilityLabel("Loading plans")
        case .failed(let message):
            VStack(spacing: 10) {
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Task { await store.loadPlans() } }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .frame(maxWidth: .infinity)
            .card(padding: 18, cornerRadius: 16)
        case .loaded:
            VStack(spacing: 10) {
                // Longest first: the best value leads
                ForEach(store.plans.sorted { $0.months > $1.months }) { plan in
                    PlanRow(
                        plan: plan,
                        savings: store.savingsPercent(for: plan),
                        isBestValue: plan.id == bestValueId,
                        isSelected: plan.id == selectedId
                    ) {
                        UISelectionFeedbackGenerator().selectionChanged()
                        selectedId = plan.id
                    }
                }
            }
        }
    }

    private var bestValueId: String? {
        store.plans
            .filter { store.savingsPercent(for: $0) != nil }
            .max { (store.savingsPercent(for: $0) ?? 0) < (store.savingsPercent(for: $1) ?? 0) }?
            .id
    }

    private var defaultPlan: PlanOption? {
        store.plans.first { $0.id == bestValueId } ?? store.plans.first
    }

    private var selectedPlan: PlanOption? {
        store.plans.first { $0.id == selectedId } ?? defaultPlan
    }

    // MARK: Footer (full renewal terms)

    private var footer: some View {
        Text(renewalTerms)
            .font(.caption)
            .foregroundColor(AppTheme.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Restore and Legal (always visible, next to the subscribe button)

    private var restoreAndLegal: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { restoreAndLegalLinks }
            VStack(spacing: 0) { restoreAndLegalLinks }
        }
        .font(.footnote.weight(.semibold))
    }

    @ViewBuilder
    private var restoreAndLegalLinks: some View {
        Button {
            Task { await store.restore() }
        } label: {
            HStack(spacing: 6) {
                if store.busy == .restoring { ProgressView().controlSize(.small).tint(AppTheme.accent) }
                Text(store.busy == .restoring ? "Restoring…" : "Restore Purchases")
            }
            .foregroundColor(AppTheme.accent)
            .frame(minHeight: 44)
        }
        .disabled(store.busy != nil)

        Button("Terms of Use") { openURL(Self.termsURL) }
            .foregroundColor(AppTheme.textSecondary)
            .frame(minHeight: 44)
        if let privacy = Self.privacyURL {
            Button("Privacy Policy") { openURL(privacy) }
                .foregroundColor(AppTheme.textSecondary)
                .frame(minHeight: 44)
        }
    }

    // MARK: Subscribe

    private var subscribeBar: some View {
        VStack(spacing: 8) {
            Button {
                guard let plan = selectedPlan else { return }
                Task {
                    if await store.purchase(plan) { purchased = true; dismiss() }
                }
            } label: {
                HStack(spacing: 8) {
                    if case .purchasing = store.busy { ProgressView().tint(AppTheme.onAccent) }
                    Text(subscribeTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(selectedPlan == nil || store.busy != nil)
            .opacity(selectedPlan == nil ? 0.5 : 1)

            // The price and renewal, next to the button (full terms below the plans)
            Text(shortTerms)
                .font(.caption)
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            restoreAndLegal
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 2)
        .background(
            Rectangle()
                .fill(AppTheme.background)
                .overlay(alignment: .top) { Rectangle().fill(AppTheme.border).frame(height: 0.5) }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var subscribeTitle: String {
        guard let plan = selectedPlan else { return "Subscribe" }
        return plan.trialText != nil ? "Start free trial" : "Subscribe for \(plan.priceText)"
    }

    private var shortTerms: String {
        guard let plan = selectedPlan else { return "Renews automatically. Cancel anytime." }
        // "1-week free trial" → "Free for 1 week, then …"
        let trial = plan.trialText.map {
            "Free for \($0.replacingOccurrences(of: " free trial", with: "").replacingOccurrences(of: "-", with: " ")), then "
        } ?? ""
        return "\(trial)\(plan.priceText) every \(plan.periodText). Cancel anytime."
    }

    /// Apple's required auto-renewal disclosure, with the selected plan's
    /// real price and period.
    private var renewalTerms: String {
        guard let plan = selectedPlan else {
            return "Subscriptions renew automatically until cancelled. Cancel anytime in Settings."
        }
        let trial = plan.trialText.map { "After the \($0), " } ?? ""
        let charge = trial.isEmpty ? "\(plan.priceText) every \(plan.periodText)" : "you'll be charged \(plan.priceText) every \(plan.periodText)"
        return "\(trial)\(trial.isEmpty ? charge.prefix(1).uppercased() + charge.dropFirst() : charge), renewing automatically until you cancel. Payment is charged to your Apple ID. Cancel anytime in Settings at least 24 hours before the period ends."
    }
}

// MARK: - Plan Row

private struct PlanRow: View {

    let plan: PlanOption
    let savings: Int?
    let isBestValue: Bool
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundColor(isSelected ? AppTheme.accent : AppTheme.textTertiary)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    if isBestValue, let savings {
                        Text("Best value · Save \(savings)%")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(AppTheme.onAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(AppTheme.accent, in: Capsule())
                    }
                    Text(plan.title)
                        .font(.headline)
                        .foregroundColor(AppTheme.textPrimary)
                    if let trial = plan.trialText {
                        Text(trial)
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(AppTheme.success)
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(plan.priceText)
                        .font(.headline)
                        .foregroundColor(AppTheme.textPrimary)
                    if let perMonth = plan.perMonthText {
                        Text(perMonth)
                            .font(.caption)
                            .foregroundColor(AppTheme.textSecondary)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(isSelected ? AppTheme.accentSoft : AppTheme.surface,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? AppTheme.accent : AppTheme.border, lineWidth: isSelected ? 2 : 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}
