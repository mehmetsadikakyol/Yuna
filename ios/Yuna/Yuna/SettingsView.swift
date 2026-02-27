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

    private let shareURL = URL(string: "https://apps.apple.com/app/id6757748187")!

    private let sideInset: CGFloat = 16

    var body: some View {
        ZStack {
            SettingsBackground()

            VStack(spacing: 16) {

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
        .alert(NSLocalizedString("Forget Me?", comment: ""), isPresented: $showForgetConfirm1) {
            Button("Cancel", role: .cancel) {}
            Button("Continue", role: .destructive) {
                showForgetConfirm2 = true
            }
        } message: {
            Text(NSLocalizedString("This will delete your chat history and saved memories on the server. This cannot be undone.", comment: ""))
        }

        // ✅ 2. confirm
        .alert(NSLocalizedString("Really delete everything?", comment: ""), isPresented: $showForgetConfirm2) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                doForgetMe()
            }
        } message: {
            Text(NSLocalizedString("Your conversations and memory will be cleared. You'll start fresh next time.", comment: ""))
        }

        // ✅ done
        .alert(NSLocalizedString("Done", comment: ""), isPresented: $showForgetDone) {
            Button(NSLocalizedString("OK", comment: "")) {}
        } message: {
            Text(NSLocalizedString("Your data has been cleared. Next chat will start fresh.", comment: ""))
        }
    }

    // MARK: - Top Bar
    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Spacer()

            Text("Settings")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)

            Spacer()

            Color.clear.frame(width: 44, height: 44)
        }
    }

    // MARK: - Header Card
    private var headerCard: some View {
        HStack(spacing: 14) {
            Image("appIconColored")
                .resizable()
                .scaledToFit()
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.41, green: 0.19, blue: 0.76),
                                    Color(red: 0.00, green: 0.79, blue: 0.65)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                )

            VStack(alignment: .leading, spacing: 4) {
                Text("Yuna")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)

                Text("Settings & support")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.50))
            }

            Spacer()

            if shouldShowUpgradeButton {
                Button {
                    Task {
                        let p = await AppRepo.cachedPlan()
                        DispatchQueue.main.async {
                            ProgressHUD.dismiss()
                            if p == .ultra {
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
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.22), radius: 18, x: 0, y: 12)
    }

    private var shouldShowUpgradeButton: Bool {
        let p = creditsPlan.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if p == "MAX" { return false }
        return true
    }

    // MARK: - List Card
    private var listCard: some View {
        VStack(spacing: 0) {
            settingsRow(
                title: NSLocalizedString("Rate & Review", comment: ""),
                icon: "star.fill",
                gradient: [Color(red: 0.96, green: 0.83, blue: 0.37), Color(red: 1.00, green: 0.60, blue: 0.15)]
            ) { requestReview() }

            dividerLine

            settingsRow(
                title: NSLocalizedString("Share App", comment: ""),
                icon: "square.and.arrow.up",
                gradient: [Color(red: 0.00, green: 0.79, blue: 0.65), Color(red: 0.00, green: 0.55, blue: 0.85)]
            ) { showShareSheet = true }

            dividerLine

            settingsRow(
                title: NSLocalizedString("Contact Us", comment: ""),
                icon: "envelope.fill",
                gradient: [Color(red: 0.41, green: 0.19, blue: 0.76), Color(red: 0.62, green: 0.22, blue: 0.92)]
            ) { openMail() }

            dividerLine

            settingsRow(
                title: NSLocalizedString("Terms of Use", comment: ""),
                icon: "doc.text.fill",
                gradient: [Color(red: 0.20, green: 0.50, blue: 0.95), Color(red: 0.10, green: 0.72, blue: 0.92)]
            ) { UIApplication.shared.open(termsURL) }

            dividerLine

            settingsRow(
                title: NSLocalizedString("Privacy Policy", comment: ""),
                icon: "hand.raised.fill",
                gradient: [Color(red: 0.55, green: 0.15, blue: 0.85), Color(red: 0.35, green: 0.10, blue: 0.70)]
            ) { UIApplication.shared.open(privacyURL) }

            // Separator before danger zone
            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 1)
                .padding(.horizontal, 14)
                .padding(.top, 8)

            dangerRow
        }
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.22), radius: 18, x: 0, y: 12)
    }

    private func settingsRow(title: String, icon: String, gradient: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: gradient,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: icon)
                        .foregroundColor(.white)
                        .font(.system(size: 13, weight: .bold))
                }
                .frame(width: 36, height: 36)

                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.30))
            }
            .padding(.horizontal, 14)
            .frame(height: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var dangerRow: some View {
        Button { showForgetConfirm1 = true } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.85, green: 0.10, blue: 0.20), Color(red: 0.65, green: 0.05, blue: 0.15)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "trash")
                        .foregroundColor(.white)
                        .font(.system(size: 13, weight: .bold))
                }
                .frame(width: 36, height: 36)

                Text(NSLocalizedString("Forget Me", comment: ""))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(red: 1.0, green: 0.35, blue: 0.35))

                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 60)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.red.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.red.opacity(0.20), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 1)
            .padding(.horizontal, 14)
    }

    // MARK: - Version
    private var versionText: some View {
        Text(appVersionText)
            .font(.system(size: 13, weight: .regular))
            .foregroundColor(.white.opacity(0.35))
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

// MARK: - Settings Background
private struct SettingsBackground: View {
    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.05, blue: 0.10).ignoresSafeArea()

            // Purple aurora — left
            RadialGradient(
                colors: [Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.38), Color.clear],
                center: .init(x: 0.05, y: 0.30),
                startRadius: 0,
                endRadius: 220
            )
            .ignoresSafeArea()

            // Teal shimmer — top right
            RadialGradient(
                colors: [Color(red: 0.00, green: 0.79, blue: 0.65).opacity(0.26), Color.clear],
                center: .init(x: 0.92, y: 0.08),
                startRadius: 0,
                endRadius: 240
            )
            .ignoresSafeArea()

            // Gold glow — bottom right
            RadialGradient(
                colors: [Color(red: 0.96, green: 0.83, blue: 0.37).opacity(0.10), Color.clear],
                center: .init(x: 0.80, y: 0.92),
                startRadius: 0,
                endRadius: 260
            )
            .ignoresSafeArea()
        }
    }
}

// MARK: - Upgrade Badge
private struct UpgradeBadge: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.up.right.circle.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)

            Text("Upgrade")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.41, green: 0.19, blue: 0.76),
                    Color(red: 0.00, green: 0.79, blue: 0.65)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
        )
        .shadow(color: Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.45), radius: 10, x: 0, y: 4)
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
