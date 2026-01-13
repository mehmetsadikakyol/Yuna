import SwiftUI
import StoreKit

struct SettingsView: View {

    @Environment(\.dismiss) private var dismiss

    /// Şimdilik manuel. Sonra pro durumuna bağlarız.
    var showProBadge: Bool = false

    @State private var showShareSheet = false

    // MARK: - URLs (şimdilik placeholder)
    private let termsURL = URL(string: "https://coreapps.co/terms")!
    private let privacyURL = URL(string: "https://coreapps.co/privacy")!
    private let tutorialsURL = URL(string: "https://coreapps.co/tutorials")!

    /// Paylaşılacak link (App Store linkini sonra koyarsın)
    private let shareURL = URL(string: "https://apps.apple.com")!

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
    }

    // MARK: - Background
    private var background: some View {
        LinearGradient(
            colors: [
                Color.black.opacity(0.35),
                Color.appBackgroundColor
            ],
            startPoint: .top,
            endPoint: .bottom
        )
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
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text("Yuna")
                    .font(.system(size: 54, weight: .bold))
                    .foregroundColor(.white.opacity(0.95))

                Spacer()
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)

            if showProBadge {
                ProBadge()
                    .padding(.trailing, 22)
                    .padding(.top, 10)
            }
        }
        .background(
            Color.black.opacity(0.15)
                .overlay(
                    LinearGradient(
                        colors: [Color.white.opacity(0.06), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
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

            // ❌ AI Enhance satırı özellikle yok
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
    }

    // MARK: - Version
    private var versionText: some View {
        Text(appVersionText)
            .font(.system(size: 20, weight: .regular))
            .foregroundColor(.white.opacity(0.75))
    }

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "Version \(version)"
    }

    // MARK: - Actions
    private func requestReview() {
        if let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
            SKStoreReviewController.requestReview(in: scene)
        }
    }

    private func openMail() {
        // En basit yöntem: Mail app’i açar. (MailCompose eklemek istersen sonra ekleriz.)
        let email = "support@coreapps.co"
        let subject = "Yuna Support"
        let body = ""
        let urlString =
        "mailto:\(email)?subject=\(subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")&body=\(body.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"

        if let url = URL(string: urlString) {
            UIApplication.shared.open(url)
        }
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
                    .font(.system(size: 22, weight: .semibold))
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
