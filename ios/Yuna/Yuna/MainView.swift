import SwiftUI

struct Spinner: UIViewRepresentable {
    func makeUIView(context: Context) -> UIActivityIndicatorView {
        let v = UIActivityIndicatorView(style: .medium)
        v.startAnimating()
        return v
    }
    func updateUIView(_ uiView: UIActivityIndicatorView, context: Context) {}
}


private func resolvedLocale(for lang: YunaLanguage) -> Locale {
    YunaLocaleResolver.resolveLocale(for: lang)
}

private func subtitle(_ lang: YunaLanguage) -> String? {
    return nil
}

private func flag(for localeId: String) -> String {
    let region = localeId.split(separator: "-").last ?? ""
    return region
        .uppercased()
        .unicodeScalars
        .compactMap { UnicodeScalar(127397 + $0.value) }
        .map { String($0) }
        .joined()
}


struct LanguageSelectorPremium: View {

    @Binding var selected: YunaLanguage
    var onChanged: ((YunaLanguage) -> Void)?

    @State private var showSheet = false

    var body: some View {
        Button {
            showSheet = true
        } label: {
            HStack(spacing: 6) {
                Text(selected.displayName)
                    .foregroundColor(.white)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)

                Image(systemName: "chevron.down")
                    .foregroundColor(.white.opacity(0.5))
                    .font(.system(size: 11, weight: .bold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.10))
                    .overlay(
                        Capsule()
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.55),
                                        Color(red: 0.00, green: 0.79, blue: 0.65).opacity(0.40)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )
            )
        }
        .sheet(isPresented: $showSheet) {
            LanguageSheetPremium(
                selected: $selected
            ) { lang in
                onChanged?(lang)
                showSheet = false
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

}

struct LanguageSheetPremium: View {

    @Binding var selected: YunaLanguage
    var onChanged: (YunaLanguage) -> Void

    var body: some View {

        VStack(spacing: 18) {

            Text("Select Language")
                .foregroundColor(.white)
                .font(.system(size: 20, weight: .bold))

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(YunaLanguage.allCases) { lang in
                        languageRow(lang)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackgroundColor)
        .preferredColorScheme(.dark)
    }

    private func languageRow(_ lang: YunaLanguage) -> some View {

        let resolved = resolvedLocale(for: lang)
        let isSelected = selected == lang

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selected = lang
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                onChanged(lang)
            }
        } label: {
            HStack(spacing: 12) {
                Text(flag(for: resolved.identifier))
                    .font(.system(size: 22))

                VStack(alignment: .leading, spacing: 3) {
                    Text(lang.displayName)
                        .foregroundColor(.white)
                        .font(.system(size: 15, weight: .semibold))
                    if let sub = subtitle(lang) {
                        Text(sub)
                            .foregroundColor(.white.opacity(0.55))
                            .font(.system(size: 12))
                    }
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.white)
                        .font(.system(size: 20))
                        .transition(.scale)
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.14) : Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(isSelected ? 0.25 : 0.08), lineWidth: 1)
            )
            .shadow(color: isSelected ? Color.white.opacity(0.15) : .clear, radius: 8)
        }
    }
}


struct MainView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.scenePhase) private var scenePhase

    @State private var showSettings = false
    @State private var showConfigure = false
    @State private var showProToast = false
    @State private var showConsentSheet = false

    @State private var settings: YunaUserSettings = YunaIdentity.getSettings()
    @State private var avatarIndex: Int = 0
    @State private var avatarName: String = ""

    private let upgradeButtonPlaceholderWidth: CGFloat = 120

    // Credits UI state
    @State private var creditsTextRemaining: Int? = nil
    @State private var creditsVoiceRemaining: Int? = nil
    @State private var creditsSubText: String = ""
    @State private var isCreditsLoading: Bool = false

    // Plan state
    @State private var creditsPlan: String = ""

    var body: some View {
        ZStack {
            YunaBackground()

            VStack(spacing: 0) {
                topBar
                    .padding(.top, 12)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)

                avatarHero
                    .padding(.horizontal, 20)
                    .padding(.top, 50)

                VStack(spacing: 10) {
                    languageRow
                    configureButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)

                Spacer(minLength: 12)

                startButton
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
            }

            if showProToast {
                proToast
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .statusBarHidden(true)
        .onAppear {
            settings = YunaIdentity.getSettings()
            avatarIndex = YunaAvatar.allCases.firstIndex(of: settings.avatar) ?? 0
            refreshAvatarName()
            UnityBridge.shared.onShowPaywall = {
                presentePaywall()
            }
            Task { await refreshCredits() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task { await refreshCredits() }
            }
        }
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView().environmentObject(appState)
        }
        .fullScreenCover(isPresented: $showConfigure, onDismiss: {
            refreshAvatarName()
            Task { await refreshCredits() }
        }) {
            AvatarConfigureView(
                avatarId: AvatarConfigRepo.shared.getSelectedAvatarId(),
                numberOfAvatars: 2
            )
            .environmentObject(appState)
        }
        .sheet(isPresented: $showConsentSheet) {
            AIDataConsentView {
                UserDefaults.standard.set(true, forKey: "yuna_ai_data_consent_v1")
                showConsentSheet = false
                launchUnity()
            } onDecline: {
                showConsentSheet = false
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        Group {
            if shouldShowUpgradeButton {
                HStack(spacing: 10) {
                    settingsButton
                    Spacer(minLength: 6)
                    creditsPill
                        .layoutPriority(2)
                    Spacer(minLength: 6)
                    upgradeButton
                        .fixedSize()
                }
            } else {
                HStack(spacing: 10) {
                    settingsButton
                    Spacer(minLength: 6)
                    creditsPill
                        .layoutPriority(2)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private var settingsButton: some View {
        Button {
            showSettings = true
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 1))
                )
        }
    }

    private var shouldShowUpgradeButton: Bool {
        let p = creditsPlan.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if p == "ULTRA" { return false }
        return true
    }

    private var upgradeButton: some View {
        Button {
            Task {
                let p = await AppRepo.cachedPlan()
                DispatchQueue.main.async {
                    ProgressHUD.dismiss()
                    if p == .ultra {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            showProToast = true
                        }
                    } else {
                        appState.route = .paywall
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 11, weight: .bold))
                Text("Upgrade")
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .frame(height: 44)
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
            .shadow(color: Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.45), radius: 10, x: 0, y: 4)
        }
    }

    private var creditsPill: some View {
        HStack(spacing: 8) {
            if isCreditsLoading {
                Spinner()
                    .frame(width: 12, height: 12)
            } else {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Color(red: 0.96, green: 0.83, blue: 0.37))
            }

            HStack(spacing: 5) {
                Text(creditsTextRemaining.map(String.init) ?? "—")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .monospacedDigit()

                Image(systemName: "text.bubble.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.65))

                Text("·")
                    .foregroundColor(.white.opacity(0.35))
                    .font(.system(size: 13, weight: .bold))

                Text(creditsVoiceRemaining.map(String.init) ?? "—")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .monospacedDigit()

                Image(systemName: "waveform")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.65))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.07))
                .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
        )
        .onTapGesture {
            Task { await refreshCredits() }
        }
    }

    // MARK: - Avatar Hero

    private var avatarHero: some View {
        VStack(spacing: 8) {
            // Section title
            HStack {
                Text("Choose your avatar")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
            }

            // Avatar image — no glow, clean border
            avatarImage(for: currentAvatar)
                .frame(maxWidth: .infinity)
                .aspectRatio(3/2, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.28),
                                    Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.55),
                                    Color(red: 0.00, green: 0.79, blue: 0.65).opacity(0.45)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                )

            // Avatar name
            Text(avatarName)
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)
                .shadow(color: Color(red: 0.00, green: 0.79, blue: 0.65).opacity(0.40), radius: 14, x: 0, y: 2)
                .onAppear { refreshAvatarName() }
                .padding(.top, 2)

            // Navigation: arrows + capsule dots
            HStack(spacing: 20) {
                Button { prevAvatar() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(width: 40, height: 40)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(0.09))
                                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                        )
                }

                HStack(spacing: 7) {
                    ForEach(0..<YunaAvatar.allCases.count, id: \.self) { i in
                        if i == avatarIndex {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 0.41, green: 0.19, blue: 0.76),
                                            Color(red: 0.00, green: 0.79, blue: 0.65)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 22, height: 7)
                        } else {
                            Circle()
                                .fill(Color.white.opacity(0.22))
                                .frame(width: 7, height: 7)
                        }
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: avatarIndex)

                Button { nextAvatar() } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(width: 40, height: 40)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(0.09))
                                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                        )
                }
            }
        }
    }

    // MARK: - Language Row

    private var languageRow: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.00, green: 0.79, blue: 0.65),
                                Color(red: 0.18, green: 0.42, blue: 0.88)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                Image(systemName: "waveform")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Language")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                Text("Speech & voice")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.42))
            }

            Spacer()

            LanguageSelectorPremium(
                selected: $settings.answerLanguage
            ) { newLang in
                YunaIdentity.clearConversationId()
                YunaIdentity.setSettings(settings)
                Task { await refreshCredits() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.09), lineWidth: 1)
                )
        )
        .onChange(of: settings.answerLanguage) { _ in
            YunaIdentity.clearConversationId()
            YunaIdentity.setSettings(settings)
            Task { await refreshCredits() }
        }
    }

    // MARK: - Configure Button

    private var configureButton: some View {
        Button {
            showConfigure = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.41, green: 0.19, blue: 0.76),
                                    Color(red: 0.62, green: 0.27, blue: 0.95)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 36, height: 36)
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                }

                Text("Configure Avatar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.32))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.09), lineWidth: 1)
                    )
            )
        }
    }

    // MARK: - Start Button

    private var startButton: some View {
        Button {
            if (AppRepo.checkFixed())
            {
                launchUnity()
            }
            else
            {
                if UserDefaults.standard.bool(forKey: "yuna_ai_data_consent_v1") {
                    launchUnity()
                } else {
                    showConsentSheet = true
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                Text("Start")
                    .font(.system(size: 19, weight: .bold))
            }
            .foregroundColor(Color(red: 0.05, green: 0.05, blue: 0.15))
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(
                LinearGradient(
                    colors: [.SellColor1, .SellColor2, .SellColor3],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: Color.SellColor1.opacity(0.55), radius: 24, x: 0, y: 10)
        }
    }

    // MARK: - Pro Toast

    private var proToast: some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: "crown.fill")
                    .foregroundColor(.yellow)
                Text("Enjoy Pro features ✨")
                    .foregroundColor(.white)
                    .font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))
            )
            .shadow(color: .black.opacity(0.25), radius: 12, x: 0, y: 6)
            .padding(.top, 54)
            Spacer()
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(.easeOut(duration: 0.22)) {
                    showProToast = false
                }
            }
        }
    }

    // MARK: - Logic (unchanged)

    public func presentePaywall() {
        appState.route = .paywall
    }

    private func launchUnity() {
        settings.avatar = currentAvatar
        YunaIdentity.setSettings(settings)
        UnityBridge.shared.setActiveAvatarId(avatarIndex)
        UnityBridge.shared.showUnity()
        UnityBridge.shared.onShowPaywall = {
            presentePaywall()
        }
    }

    private func refreshAvatarName() {
        avatarName = AvatarConfigRepo.shared
            .getConfig(avatarId: avatarIndex, numberOfAvatars: 2)
            .assistantName
    }

    private var currentAvatar: YunaAvatar {
        let all = YunaAvatar.allCases
        return all[max(0, min(avatarIndex, all.count - 1))]
    }

    private func prevAvatar() {
        let all = YunaAvatar.allCases
        avatarIndex = (avatarIndex - 1 + all.count) % all.count
        UnityBridge.shared.setActiveAvatarId(avatarIndex)
        settings.avatar = currentAvatar
        YunaIdentity.setSettings(settings)
        refreshAvatarName()
    }

    private func nextAvatar() {
        let all = YunaAvatar.allCases
        avatarIndex = (avatarIndex + 1) % all.count
        UnityBridge.shared.setActiveAvatarId(avatarIndex)
        settings.avatar = currentAvatar
        YunaIdentity.setSettings(settings)
        refreshAvatarName()
    }

    @ViewBuilder
    private func avatarImage(for avatar: YunaAvatar) -> some View {
        if UIImage(named: avatar.imageAssetName) != nil {
            Image(avatar.imageAssetName)
                .resizable()
                .scaledToFill()
        } else {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    Image(systemName: "person.crop.square")
                        .foregroundColor(.white.opacity(0.35))
                        .font(.system(size: 28, weight: .semibold))
                )
        }
    }

    // MARK: - Credits Networking

    public struct PlanLimitEntry: Decodable {
        let voiceLimit: Int?
        let textLimit: Int?
    }

    public struct PlanLimitsMap: Decodable {
        let free: PlanLimitEntry?
        let plus: PlanLimitEntry?
        let pro: PlanLimitEntry?
        let ultra: PlanLimitEntry?
    }

    public struct CreditsResponse: Decodable {
        let ok: Bool?
        let userId: String?
        let day: String?
        let plan: String?

        let voiceUsed: Int?
        let textUsed: Int?
        let voiceLimit: Int?
        let textLimit: Int?

        let voiceRemaining: Int?
        let textRemaining: Int?

        let planLimits: PlanLimitsMap?
    }

    private func creditsBaseURL() -> String {
        return "https://yuna-api.coreapps.co"
    }

    private func currentUserIdSafe() -> String {
        return YunaIdentity.getOrCreateUserId()
    }

    @MainActor
    private func refreshCredits() async {
        let userId = currentUserIdSafe().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userId.isEmpty else {
            creditsTextRemaining = nil
            creditsVoiceRemaining = nil
            creditsSubText = ""
            creditsPlan = ""
            return
        }

        print("🧠 refreshCredits userId=", userId)

        let base = creditsBaseURL()
        guard var comps = URLComponents(string: base + "/credits") else { return }
        comps.queryItems = [URLQueryItem(name: "userId", value: userId)]
        guard let url = comps.url else { return }

        let token = "<APP_AUTH_TOKEN>"

        isCreditsLoading = true
        defer { isCreditsLoading = false }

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
                creditsTextRemaining = nil
                creditsVoiceRemaining = nil
                creditsSubText = ""
                creditsPlan = ""
                return
            }

            let decoded = try JSONDecoder().decode(CreditsResponse.self, from: data)

            let plan = (decoded.plan ?? "").uppercased()
            let tRem = decoded.textRemaining ?? max(0, (decoded.textLimit ?? 0) - (decoded.textUsed ?? 0))
            let vRem = decoded.voiceRemaining ?? max(0, (decoded.voiceLimit ?? 0) - (decoded.voiceUsed ?? 0))

            creditsPlan = plan
            creditsTextRemaining = tRem
            creditsVoiceRemaining = vRem
            creditsSubText = plan.isEmpty ? "" : NSLocalizedString("Daily", comment: "") + " • \(plan)"

            print("🧾 credits response plan=", decoded.plan ?? "nil", "respUserId=", decoded.userId ?? "nil")

            let raw = String(decoded.plan ?? "free").lowercased()
            if let plan = AppRepo.Plan(rawValue: raw) {
                AppRepo.setCachedPlan(plan)
            }

        } catch {
            creditsTextRemaining = nil
            creditsVoiceRemaining = nil
            creditsSubText = ""
            creditsPlan = ""
        }
    }
}

// MARK: - Background

private struct YunaBackground: View {
    var body: some View {
        ZStack {
            // Logo background — very deep navy
            LinearGradient(
                colors: [
                    Color(red: 0.040, green: 0.038, blue: 0.105),
                    Color(red: 0.030, green: 0.035, blue: 0.115)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Logo purple arc — left glow (reduced)
            RadialGradient(
                colors: [
                    Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.38),
                    Color.clear
                ],
                center: .init(x: 0.15, y: 0.12),
                startRadius: 10,
                endRadius: 220
            )
            .ignoresSafeArea()

            // Logo teal/cyan arc — top-right shimmer
            RadialGradient(
                colors: [
                    Color(red: 0.00, green: 0.79, blue: 0.65).opacity(0.26),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 240
            )
            .ignoresSafeArea()

            // Logo gold arc — very subtle warm tint at bottom-right
            RadialGradient(
                colors: [
                    Color(red: 0.96, green: 0.83, blue: 0.37).opacity(0.10),
                    Color.clear
                ],
                center: .init(x: 0.85, y: 0.6),
                startRadius: 0,
                endRadius: 260
            )
            .ignoresSafeArea()
        }
    }
}

// MARK: - AI Data Consent Sheet

struct AIDataConsentView: View {
    var onAgree: () -> Void
    var onDecline: () -> Void

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.07, blue: 0.12)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 40, height: 5)
                    .padding(.top, 16)
                    .padding(.bottom, 28)

                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.4, green: 0.3, blue: 0.9),
                                         Color(red: 0.6, green: 0.4, blue: 1.0)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 68, height: 68)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.white)
                }
                .padding(.bottom, 20)

                Text("Data & Privacy")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.bottom, 18)

                VStack(alignment: .leading, spacing: 14) {
                    consentRow(
                        icon: "brain.head.profile",
                        text: NSLocalizedString("When you send messages in Yuna, your submitted text and conversation context will be securely transmitted to **Google** (Gemini AI models) to generate AI responses.", comment: "")
                    )
                    consentRow(
                        icon: "waveform",
                        text: NSLocalizedString("If voice output is enabled, generated text may be transmitted to **ElevenLabs** to create speech audio.", comment: "")
                    )
                    consentRow(
                        icon: "photo",
                        text: NSLocalizedString("If you share a photo, the image will be securely transmitted to **Google** (Gemini AI models) for analysis. Images are not stored or used beyond generating your response.", comment: "")
                    )
                    consentRow(
                        icon: "hand.raised.fill",
                        text: NSLocalizedString("Your data is used only to provide the AI features and is **not used for advertising**.", comment: "")
                    )
                    consentRow(
                        icon: "trash",
                        text: NSLocalizedString("You can delete all your data at any time by tapping **Forget Me** in the Settings menu.", comment: "")
                    )
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)

                Button(action: onAgree) {
                    Text("Agree & Continue")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            LinearGradient(
                                colors: [.SellColor1, .SellColor2, .SellColor3],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .padding(.horizontal, 24)

                Button(action: onDecline) {
                    Text("Not Now")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white.opacity(0.5))
                        .frame(height: 48)
                }
                .padding(.bottom, 8)
            }
        }
        .presentationDetents([.fraction(0.88)])
        .presentationDragIndicator(.hidden)
        .preferredColorScheme(.dark)
    }

    private func consentRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(Color(red: 0.6, green: 0.5, blue: 1.0))
                .frame(width: 24)
                .padding(.top, 1)
            Text(.init(text))
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.80))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
