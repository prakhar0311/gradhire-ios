import SwiftUI
import AuthenticationServices
import GoogleSignInSwift

// MARK: - Account Button

/// Toolbar button: opens the account sheet when signed in. Guests see a
/// small "Guest" chip that opens the shared sign-in sheet.
struct AccountButton: View {

    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var resumeManager: ResumeManager
    @EnvironmentObject private var tracker: TrackerStore
    @State private var showAccount = false

    var body: some View {
        Button {
            if session.isGuest {
                session.requireAccount(.general)
            } else {
                showAccount = true
            }
        } label: {
            HStack(spacing: 6) {
                if session.isGuest {
                    Text("Guest")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(AppTheme.textSecondary)
                        .padding(.leading, 10)
                }
                Image(systemName: auth.user == nil ? "person.crop.circle" : "person.crop.circle.fill")
                    .font(.body)
                    .foregroundColor(auth.user == nil ? AppTheme.textSecondary : AppTheme.accent)
                    .frame(width: 34, height: 34)
            }
        }
        .accessibilityLabel(session.isGuest ? "Guest. Sign in to save your progress" : "Account")
        .sheet(isPresented: $showAccount) {
            AccountView()
                .environmentObject(auth)
                .environmentObject(session)
                .environmentObject(resumeManager)
                .environmentObject(tracker)
        }
    }
}

// MARK: - Account View

struct AccountView: View {

    /// Why sign-in was asked for (e.g. a guest tapped bookmark)
    var reason: String? = nil
    var detail: String? = nil
    /// Close the sheet once signed in, so the user is back where they were
    var dismissOnSignIn = false

    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var resumeManager: ResumeManager
    @EnvironmentObject private var tracker: TrackerStore
    @Environment(\.dismiss) private var dismiss

    @State private var confirmDelete = false
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        switch auth.state {
                        case .loading:
                            ProgressView()
                                .tint(AppTheme.accent)
                                .padding(.top, 80)
                        case .signedOut:
                            signInContent
                        case .signedIn(let user):
                            accountContent(user)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.background, for: .navigationBar)
            .navigationTitle("Account")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(AppTheme.accent)
                }
            }
        }
        .onChange(of: auth.user?.id) { _, id in
            if dismissOnSignIn, id != nil { dismiss() }
        }
        .alert("Sign out with unsynced changes?", isPresented: $confirmSignOut) {
            Button("Sign Out", role: .destructive) {
                Task { await auth.signOut() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(tracker.pendingCount) tracker change\(tracker.pendingCount == 1 ? "" : "s") haven't synced yet and will be lost. Connect to the internet first to keep them.")
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { auth.errorMessage != nil },
                set: { if !$0 { auth.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { auth.errorMessage = nil }
        } message: {
            Text(auth.errorMessage ?? "")
        }
        .alert("Delete your account?", isPresented: $confirmDelete) {
            Button("Delete Account", role: .destructive) {
                Task {
                    if await auth.deleteAccount() { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                auth.user?.provider == "apple"
                ? "This permanently deletes your account and everything saved to it, including resumes. You'll confirm with Apple first. This can't be undone.\(subscriptionNote)"
                : "This permanently deletes your account and everything saved to it, including resumes. This can't be undone.\(subscriptionNote)"
            )
        }
    }

    // MARK: Signed Out

    private var signInContent: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.title.weight(.semibold))
                .foregroundColor(AppTheme.accent)
                .frame(width: 64, height: 64)
                .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.top, 12)
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(reason ?? "Sign in to GradHire")
                    .font(.title2.bold())
                    .foregroundColor(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(detail ?? "Save jobs, track your applications and keep your resume with your account. You can keep using GradHire as a guest.")
                    .font(.subheadline)
                    .foregroundColor(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SignInButtons()
                .padding(.top, 6)

            Button("Not now") { dismiss() }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppTheme.textSecondary)
                .frame(minHeight: 44)
                .padding(.top, 4)
        }
    }

    // MARK: Signed In

    private func accountContent(_ user: AuthUser) -> some View {
        VStack(spacing: 14) {
            glassCard {
                HStack(spacing: 14) {
                    Text(initials(for: user))
                        .font(.headline)
                        .foregroundColor(AppTheme.accent)
                        .frame(width: 52, height: 52)
                        .background(AppTheme.accentSoft, in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(user.name ?? "GradHire member")
                            .font(.headline)
                            .foregroundColor(AppTheme.textPrimary)
                        if let email = user.email {
                            Text(email)
                                .font(.subheadline)
                                .foregroundColor(AppTheme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Text(providerLabel(user.provider))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppTheme.textSecondary)
                            .padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                }
            }

            AccountPlanSection()

            resumeStatus

            Button {
                Task { await signOut() }
            } label: {
                Text("Sign Out")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundColor(AppTheme.textPrimary)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.border, lineWidth: 1))
            }
            .disabled(auth.isWorking)

            Button {
                confirmDelete = true
            } label: {
                Text("Delete Account")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundColor(AppTheme.danger)
                    .background(AppTheme.dangerSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(auth.isWorking)
            .overlay {
                if auth.isWorking {
                    ProgressView().tint(AppTheme.danger)
                }
            }

            Text("Deleting your account removes your profile, saved resumes and everything else stored with it.")
                .font(.footnote)
                .foregroundColor(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            #if DEBUG
            // Debug builds only: checks crash reporting end to end. Run the
            // app from the home screen (not Xcode), tap, then reopen it.
            Button("Send test crash (debug only)") {
                fatalError("Crashlytics test crash")
            }
            .font(.footnote.weight(.semibold))
            .foregroundColor(AppTheme.textSecondary)
            .padding(.top, 8)
            #endif
        }
    }

    @ViewBuilder
    private var resumeStatus: some View {
        switch resumeManager.saveStatus {
        case .idle:
            EmptyView()
        case .saving:
            notice("Saving your resume…", showsProgress: true)
        case .saved:
            notice("Your resume is saved to your account.", icon: "checkmark.circle.fill")
        case .failed(let message):
            notice("Couldn't save your resume. \(message)", icon: "exclamationmark.circle.fill")
        }
    }

    // MARK: Helpers

    /// Deleting the account doesn't cancel an App Store subscription
    private var subscriptionNote: String {
        let store = SubscriptionStore.shared
        guard store.store.premium || store.status?.subscription?.active == true else { return "" }
        return "\n\nYour Premium subscription isn't cancelled by this. Cancel it in Settings > Apple Account > Subscriptions."
    }

    /// Tries to sync tracker changes first; asks before losing any.
    private func signOut() async {
        if tracker.pendingCount > 0 {
            await tracker.sync()
            if tracker.pendingCount > 0 {
                confirmSignOut = true
                return
            }
        }
        await auth.signOut()
    }

    private func initials(for user: AuthUser) -> String {
        let source = user.name ?? user.email ?? "G"
        let parts = source.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "G" : letters.joined()
    }

    private func providerLabel(_ provider: String?) -> String {
        switch provider {
        case "apple":  return "Signed in with Apple"
        case "google": return "Signed in with Google"
        default:       return "Signed in"
        }
    }

    private func notice(_ text: String, icon: String = "info.circle.fill", showsProgress: Bool = false) -> some View {
        HStack(spacing: 10) {
            if showsProgress {
                ProgressView().tint(AppTheme.accent)
            } else {
                Image(systemName: icon)
                    .foregroundColor(AppTheme.accent)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.subheadline)
                .foregroundColor(AppTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func glassCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 18, cornerRadius: 18)
    }
}

// MARK: - Sign-in Buttons

/// The official Sign in with Apple and Google buttons, shared by the Welcome
/// screen and the sign-in sheet.
struct SignInButtons: View {

    @EnvironmentObject private var auth: AuthViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if auth.isConfigured {
            VStack(spacing: 12) {
                SignInWithAppleButton(.signIn) { request in
                    auth.prepareAppleRequest(request)
                } onCompletion: { result in
                    Task { await auth.completeAppleSignIn(result) }
                }
                // Apple's guidelines: black on light backgrounds, white on dark
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .id(colorScheme)
                .frame(height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                GoogleSignInButton(scheme: colorScheme == .dark ? .dark : .light, style: .wide, state: auth.isWorking ? .disabled : .normal) {
                    Task { await auth.signInWithGoogle() }
                }
                .frame(height: 50)
            }
            .disabled(auth.isWorking)
            .overlay {
                if auth.isWorking {
                    ProgressView().tint(AppTheme.accent)
                }
            }
        } else {
            Text("Sign-in isn't available right now.")
                .font(.subheadline)
                .foregroundColor(AppTheme.textSecondary)
        }
    }
}
