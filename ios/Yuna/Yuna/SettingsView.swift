import SwiftUI
import StoreKit

struct SettingsView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var appState: AppState

    @State private var showShareSheet = false

    // ✅ Forget Me UI state
    @State private var showForgetConfirm1 = false
    @State private var showForgetConfirm2 = false
    @State private var showForgetDone = false

    // ✅ Plan state (FREE / PLUS / PRO / MAX ...)
    @State private var creditsPlan: String = ""

    // MARK: - URLs
    private let termsURL = URL(string: "https://yuna.coreapps.co/terms-of-use.html")!
    private let privacyURL = URL(string: "https://yuna.coreapps.co/privacy-policy.html")!

    /// Paylaşılacak link
    private let shareURL = URL(string: "https://apps.apple.com/app/id6757748187")!

    private let sideInset: CGFloat = 16

    var body: some View {
        ZStack {
            ModernBackground()

            VStack(spacing: 14) {

                topBar
                    .padding(.horizontal, sideInset)
                    .padding(.top, 12)

                headerCard
                    .padding(.horizontal, sideInset)

                listCard
                    .padding(.horizontal, sideInset)

                Spacer(minLength: 0)

                versionText
                    .padding(.bottom, 36)
            }
        }
        .statusBarHidden(true)
        .onAppear {
            Task { await refreshCreditsPlan() }
        }
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(activityItems: [shareURL])
        }

        // ✅ 1. confirm
        .alert("Forget Me?", isPresented: $showForgetConfirm1) {
            Button("Cancel", role: .cancel) {}
            Button("Continue", role: .destructive) {
                showForgetConfirm2 = true
            }
        } message: {
            Text("This will delete your chat history and saved memories on the server. This cannot be undone.")
        }

        // ✅ 2. confirm
        .alert("Really delete everything?", isPresented: $showForgetConfirm2) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                doForgetMe()
            }
        } message: {
            Text("Your conversations and memory will be cleared. You’ll start fresh next time.")
        }

        // ✅ done
        .alert("Done", isPresented: $showForgetDone) {
            Button("OK") {}
        } message: {
            Text("Your data has been cleared. Next chat will start fresh.")
        }
    }

    // MARK: - Top Bar (Back + Title)
    private var topBar: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text("Back")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(height: 44)
                .padding(.horizontal, 14)
                .background(.ultraThinMaterial.opacity(0.24))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
            }

            Spacer()

            Text("Settings")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)

            Spacer()

            // title centering
            Color.clear.frame(width: 80, height: 44)
        }
    }

    // MARK: - Header (Icon + App Name + Upgrade)
    private var headerCard: some View {
        ModernCard {
            HStack(spacing: 14) {
                Image("appIconColored")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text("Yuna")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundColor(.white.opacity(0.95))

                    Text("Settings & support")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white.opacity(0.55))
                }

                Spacer()

                if shouldShowUpgradeButton {
                    Button {
                        Task {
                            let p = await AppRepo.cachedPlan()
                            DispatchQueue.main.async {
                                ProgressHUD.dismiss()
                                if p == .ultra {
                                    // Normalde PRO'da zaten buton görünmüyor.
                                    // Race condition olursa sessizce kapat.
                                    creditsPlan = "ULTRA"
                                } else {
                                    appState.route = .paywall
                                }
                            }
                        }
                    } label: {
                        UpgradeBadge()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var shouldShowUpgradeButton: Bool {
        let p = creditsPlan.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        // MAX'ta görünmesin
        if p == "MAX" { return false }

        // ŞU AN: PRO'da görünmesin
        // İleride "PRO'da da görünsün, MAX'ta görünmesin" dersen:
        // bu satırı kaldırman yeterli.
        if p == "PRO" { return false }

        // FREE, PLUS, "" (unknown) -> göster
        return true
    }

    // MARK: - List Card
    private var listCard: some View {
        ModernCard {
            VStack(spacing: 0) {
                SettingsRowModern(title: NSLocalizedString("Rate & Review", comment: ""), icon: "star.fill", tint: .yellow) {
                    requestReview()
                }

                DividerLine()

                SettingsRowModern(title: NSLocalizedString("Share App", comment: ""), icon: "square.and.arrow.up", tint: .white.opacity(0.9)) {
                    showShareSheet = true
                }

                DividerLine()

                SettingsRowModern(title: NSLocalizedString("Contact Us", comment: ""), icon: "envelope.fill", tint: .white.opacity(0.9)) {
                    openMail()
                }

                DividerLine()

                SettingsRowModern(title: NSLocalizedString("Terms of Use", comment: ""), icon: "doc.text.fill", tint: .white.opacity(0.9)) {
                    UIApplication.shared.open(termsURL)
                }

                DividerLine()

                SettingsRowModern(title: NSLocalizedString("Privacy Policy", comment: ""), icon: "hand.raised.fill", tint: .white.opacity(0.9)) {
                    UIApplication.shared.open(privacyURL)
                }

                // spacing before danger
                Rectangle()
                    .fill(Color.clear)
                    .frame(height: 10)

                DangerRowModern(title: NSLocalizedString("Forget Me", comment: "")) {
                    showForgetConfirm1 = true
                }
            }
        }
    }

    // MARK: - Version
    private var versionText: some View {
        Text(appVersionText)
            .font(.system(size: 14, weight: .regular))
            .foregroundColor(.white.opacity(0.70))
    }

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "Version \(version)"
    }

    // MARK: - Actions
    private func requestReview() {
        var components = URLComponents(url: shareURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "action", value: "write-review")]
        guard let writeReviewURL = components?.url else { return }
        UIApplication.shared.open(writeReviewURL)
    }

    private func openMail() {
        let appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
        if let emailURL = URL(string: "mailto:support@coreapps.co?subject=Yuna%20Review%20-%20V.\(appVersion)") {
            UIApplication.shared.open(emailURL, options: [:], completionHandler: nil)
        }
    }

    private func doForgetMe() {
        UnityBridge.shared.forgetMe()
        showForgetDone = true
    }

    // MARK: - Credits (plan only)
    private struct CreditsResponse: Decodable {
        let ok: Bool?
        let plan: String?
    }

    private func creditsBaseURL() -> String {
        return "https://yuna-api.coreapps.co"
    }

    private func currentUserIdSafe() -> String {
        if let fn = (YunaIdentity.getOrCreateUserId as (() -> String)?) {
            return fn()
        }
        return ""
    }

    @MainActor
    private func refreshCreditsPlan() async {
        let userId = currentUserIdSafe().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userId.isEmpty else {
            creditsPlan = ""
            return
        }

        let base = creditsBaseURL()
        guard var comps = URLComponents(string: base + "/credits") else { return }
        comps.queryItems = [URLQueryItem(name: "userId", value: userId)]
        guard let url = comps.url else { return }

        let token = "<APP_AUTH_TOKEN>"

        do {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !token.isEmpty {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }

            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return }
            guard (200...299).contains(http.statusCode) else {
                creditsPlan = ""
                return
            }

            let decoded = try JSONDecoder().decode(CreditsResponse.self, from: data)
            creditsPlan = (decoded.plan ?? "").uppercased()
        } catch {
            creditsPlan = ""
        }
    }
}

// MARK: - Modern Row
private struct SettingsRowModern: View {
    let title: String
    let icon: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                    Image(systemName: icon)
                        .foregroundColor(tint)
                        .font(.system(size: 14, weight: .bold))
                }
                .frame(width: 40, height: 40)

                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))

                Spacer()

                Image(systemName: "arrow.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.55))
            }
            .padding(.horizontal, 14)
            .frame(height: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Danger Row
private struct DangerRowModern: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.red.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.red.opacity(0.22), lineWidth: 1)
                        )
                    Image(systemName: "trash")
                        .foregroundColor(.red.opacity(0.90))
                        .font(.system(size: 14, weight: .bold))
                }
                .frame(width: 40, height: 40)

                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.red.opacity(0.92))

                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 66)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.red.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.red.opacity(0.18), lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 2)
        .padding(.bottom, 2)
    }
}

// MARK: - Upgrade Badge (same vibe)
private struct UpgradeBadge: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.up.right.circle.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)

            Text("Upgrade")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 80/255, green: 60/255, blue: 230/255),
                    Color(red: 255/255, green: 60/255, blue: 140/255)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.25), radius: 10, x: 0, y: 6)
    }
}

// MARK: - Divider
private struct DividerLine: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 1)
            .padding(.horizontal, 14)
    }
}

// MARK: - Shared modern background + card
private struct ModernBackground: View {
    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            RadialGradient(
                colors: [Color.white.opacity(0.10), Color.clear],
                center: .topTrailing,
                startRadius: 40,
                endRadius: 340
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [Color.white.opacity(0.06), Color.clear],
                center: .bottomLeading,
                startRadius: 40,
                endRadius: 360
            )
            .ignoresSafeArea()
        }
    }
}

private struct ModernCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(16)
        .background(.ultraThinMaterial.opacity(0.18))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.22), radius: 18, x: 0, y: 12)
    }
}

// MARK: - Share Sheet
private struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]
    let applicationActivities: [UIActivity]? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
