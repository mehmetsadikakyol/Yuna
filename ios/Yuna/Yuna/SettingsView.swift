import SwiftUI
import StoreKit

struct SettingsView: View {

    @Environment(\.dismiss) private var dismiss

    /// Şimdilik manuel. Sonra pro durumuna bağlarız.
    var showProBadge: Bool = true

    @State private var showShareSheet = false

    // ✅ Forget Me UI state
    @State private var showForgetConfirm1 = false
    @State private var showForgetConfirm2 = false
    @State private var showForgetDone = false

    // MARK: - URLs (şimdilik placeholder)
    private let termsURL = URL(string: "https://yuna.coreapps.co/terms-of-use.html")!
    private let privacyURL = URL(string: "https://yuna.coreapps.co/privacy-policy.html")!

    /// Paylaşılacak link (App Store linkini sonra koyarsın)
    private let shareURL = URL(string: "https://apps.apple.com/app/id6757748187")!

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                topBar
                header
                listSection

                Spacer(minLength: 0)

                versionText
                    .padding(.bottom, 40)
            }
        }
        .statusBarHidden(true)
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

    // MARK: - Background
    private var background: some View {
        Color.appBackgroundColor
            .ignoresSafeArea()
    }

    // MARK: - Top Bar (Back + Title)
    private var topBar: some View {
        ZStack {
            Text("Settings")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white.opacity(0.9))

            HStack {
                Button {
                    dismiss()
                } label: {
                    Text("Back")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.08))
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                                )
                        )
                }

                Spacer()
            }
            .padding(.horizontal, 18)
        }
        .padding(.top, 14)
        .padding(.bottom, 14)
    }

    // MARK: - Header (Icon + App Name + PRO)
    private var header: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 14) {
                Image("appIconColored")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text("Yuna")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundColor(.white.opacity(0.95))

                Spacer()
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)

            if showProBadge {
                ProBadge()
                    .padding(.trailing, 30)
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - Rows
    private var listSection: some View {
        VStack(spacing: 14) {
            SettingsRow(title: "Rate & Review") {
                requestReview()
            }

            SettingsRow(title: "Share App") {
                showShareSheet = true
            }

            SettingsRow(title: "Contact Us") {
                openMail()
            }

            SettingsRow(title: "Terms of Use") {
                UIApplication.shared.open(termsURL)
            }

            SettingsRow(title: "Privacy Policy") {
                UIApplication.shared.open(privacyURL)
            }

            // ✅ Danger Zone (Forget Me)
            DangerRow(title: "Forget Me") {
                showForgetConfirm1 = true
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
    }

    // MARK: - Version
    private var versionText: some View {
        Text(appVersionText)
            .font(.system(size: 14, weight: .regular))
            .foregroundColor(.white.opacity(0.75))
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
        // ✅ Server delete + local conversationId clear (senin UnityBridge.forgetMe() bunu yapıyor)
        UnityBridge.shared.forgetMe()

        // UI feedback (biz server dönüşünü beklemiyoruz; basit UX)
        showForgetDone = true
    }
}

// MARK: - Row Component
private struct SettingsRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))

                Spacer()

                Image(systemName: "arrow.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 22)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Danger Row (Forget Me)
private struct DangerRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.red.opacity(0.92))

                Spacer()

                Image(systemName: "trash")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.red.opacity(0.9))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 22)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.red.opacity(0.22), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - PRO Badge
private struct ProBadge: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "crown.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)

            Text("PRO")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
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
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
