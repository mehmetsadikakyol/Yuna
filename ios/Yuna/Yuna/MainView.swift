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

private func displayTitle(_ lang: YunaLanguage) -> String {
    if lang == .auto {
        let resolved = resolvedLocale(for: lang)
        return "Auto (\(resolved.identifier))"
    }
    return lang.displayName
}

private func subtitle(_ lang: YunaLanguage) -> String? {
    if lang == .auto {
        return "Uses your device language"
    }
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

            HStack(spacing: 8) {

                Text(displayTitle(selected))
                    .foregroundColor(.white)
                    .font(.system(size: 14, weight: .semibold))

                Image(systemName: "chevron.down")
                    .foregroundColor(.white.opacity(0.6))
                    .font(.system(size: 12, weight: .bold))
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.10))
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

        ZStack {

            Color.appBackgroundColor.ignoresSafeArea()

            VStack(spacing: 18) {

                Capsule()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 36, height: 5)
                    .padding(.top, 6)

                Text("Select Language")
                    .foregroundColor(.white)
                    .font(.system(size: 20, weight: .bold))

                ScrollView {
                    VStack(spacing: 10) {

                        // ⭐ Auto en üstte
                        languageRow(.auto)

                        ForEach(
                            YunaLanguage.allCases.filter { $0 != .auto }
                        ) { lang in
                            languageRow(lang)
                        }
                    }
                }
            }
            .padding(20)
        }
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

                // ⭐ Flag
                Text(flag(for: resolved.identifier))
                    .font(.system(size: 22))

                VStack(alignment: .leading, spacing: 3) {

                    Text(displayTitle(lang))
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
                RoundedRectangle(cornerRadius: 16)
                    .fill(isSelected
                          ? Color.white.opacity(0.14)
                          : Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.white.opacity(isSelected ? 0.25 : 0.08))
                    )
            )
            .shadow(
                color: isSelected
                ? Color.white.opacity(0.15)
                : .clear,
                radius: 8
            )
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
    
    private let upgradeButtonPlaceholderWidth: CGFloat = 120 // Upgrade görünürken sağ kolon dengesi

    // ✅ Credits UI state
    @State private var creditsTextRemaining: Int? = nil
    @State private var creditsVoiceRemaining: Int? = nil
    @State private var creditsSubText: String = ""
    @State private var isCreditsLoading: Bool = false

    // ✅ Plan state (FREE / PLUS / PRO / MAX etc.)
    @State private var creditsPlan: String = ""

    var body: some View {
        ZStack {
            ModernBackground()

            VStack(spacing: 16) {

                topBar
                    .padding(.top, 12)
                    .padding(.horizontal, 18)

                Spacer(minLength: 8)

                languageCard
                    .padding(.horizontal, 16)

                Spacer(minLength: 10)

                avatarCard
                    .padding(.horizontal, 16)

                configureButton
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                Spacer(minLength: 14)

                startButton

                Spacer(minLength: 12)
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

    // MARK: - UI Pieces

   
    private var topBar: some View {
        Group {
            if shouldShowUpgradeButton {
                // FREE/PLUS: Credits ortada kalsın, sağda Upgrade olsun (3 kolon dengeli)
                HStack(spacing: 12) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 46, height: 46)
                            .background(.ultraThinMaterial.opacity(0.24))
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                            )
                    }

                    Spacer(minLength: 8)

                    creditsPill
                        .layoutPriority(2)

                    Spacer(minLength: 8)

                    upgradeButton
                        .layoutPriority(0)
                        .fixedSize()
                }
            } else {
                // PRO/MAX: Upgrade yok → credits sağa yaslı dursun
                HStack(spacing: 12) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 46, height: 46)
                            .background(.ultraThinMaterial.opacity(0.24))
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                            )
                    }

                    Spacer(minLength: 8)

                    creditsPill
                        .layoutPriority(2)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private var shouldShowUpgradeButton: Bool {
        let p = creditsPlan.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        // İleride MAX eklenince: MAX'ta görünmesin.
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
                        // Pro user zaten upgrade butonu normalde görünmüyor ama
                        // race condition vs. olursa tatlı bir feedback kalsın.
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            showProToast = true
                        }
                    } else {
                        appState.route = .paywall
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.right.circle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)

                Text("Upgrade")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 16)
            .frame(height: 46)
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
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.24), radius: 10, x: 0, y: 6)
        }
    }

    private var creditsPill: some View {
        HStack(spacing: 10) {
            if isCreditsLoading {
                Spinner()
                    .frame(width: 14, height: 14)
            } else {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color.white.opacity(0.9))
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(creditsTextRemaining.map(String.init) ?? "—")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .monospacedDigit()

                    Image(systemName: "text.bubble.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))

                    Text("•")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white.opacity(0.65))

                    Text(creditsVoiceRemaining.map(String.init) ?? "—")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .monospacedDigit()

                    Image(systemName: "waveform")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
          
                if !creditsSubText.isEmpty {
                    Text(creditsSubText)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
        }
        .frame(minWidth: 125)
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(.ultraThinMaterial.opacity(0.20))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .onTapGesture {
            Task { await refreshCredits() }
        }
    }

    private var languageCard: some View {
        ModernCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Language")
                        .foregroundColor(.white)
                        .font(.system(size: 20, weight: .bold))

                    Spacer()

                    Image(systemName: "waveform")
                        .foregroundColor(.white.opacity(0.65))
                        .font(.system(size: 14, weight: .semibold))
                }

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Speech & voice")
                            .foregroundColor(.white.opacity(0.85))
                            .font(.system(size: 13, weight: .semibold))

                        Text("Used for speech recognition and voice features.")
                            .foregroundColor(.white.opacity(0.55))
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(2)
                    }

                    Spacer(minLength: 8)

                    LanguageSelectorPremium(
                        selected: $settings.answerLanguage
                    ) { newLang in
                        YunaIdentity.clearConversationId()
                        YunaIdentity.setSettings(settings)
                        Task { await refreshCredits() }
                    }
                }
            }
        }
        .onChange(of: settings.answerLanguage) { _ in
            YunaIdentity.clearConversationId()
            YunaIdentity.setSettings(settings)
            Task { await refreshCredits() }
        }
    }

    private func refreshAvatarName() {
        avatarName = AvatarConfigRepo.shared
            .getConfig(avatarId: avatarIndex, numberOfAvatars: 2)
            .assistantName
    }

    private var avatarCard: some View {
        ModernCard {
            VStack(spacing: 12) {
                HStack {
                    Text("Choose your avatar")
                        .foregroundColor(.white)
                        .font(.system(size: 20, weight: .bold))
                    Spacer()
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )

                    VStack(spacing: 10) {
                        avatarImage(for: currentAvatar)
                            .frame(height: 170)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                            )

                        Text(avatarName)
                            .foregroundColor(.white.opacity(0.92))
                            .font(.system(size: 14, weight: .semibold))
                            .onAppear { refreshAvatarName() }

                        avatarControls
                            .padding(.top, 2)
                    }
                    .padding(.vertical, 14)
                    .padding(.horizontal, 14)
                }
                .frame(height: 258)
            }
        }
    }

    private var avatarControls: some View {
        HStack(spacing: 12) {
            Button { prevAvatar() } label: {
                Image(systemName: "chevron.left")
                    .foregroundColor(.white)
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial.opacity(0.20))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )
            }

            HStack(spacing: 6) {
                ForEach(0..<YunaAvatar.allCases.count, id: \.self) { i in
                    Circle()
                        .fill(Color.white.opacity(i == avatarIndex ? 0.95 : 0.25))
                        .frame(width: i == avatarIndex ? 7 : 6, height: i == avatarIndex ? 7 : 6)
                        .animation(.easeOut(duration: 0.18), value: avatarIndex)
                }
            }
            .padding(.horizontal, 6)

            Button { nextAvatar() } label: {
                Image(systemName: "chevron.right")
                    .foregroundColor(.white)
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial.opacity(0.20))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )
            }
        }
    }

    private var configureButton: some View {
        Button {
            showConfigure = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))

                Text("Configure Avatar")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.45))
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
        }
    }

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

    private var startButton: some View {
        Button {
            if UserDefaults.standard.bool(forKey: "yuna_ai_data_consent_v1") {
                launchUnity()
            } else {
                showConsentSheet = true
            }
        } label: {
            Text("Start")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.black)
                .frame(width: 270, height: 60)
                .background(
                    LinearGradient(
                        colors: [.SellColor1, .SellColor2, .SellColor3],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: Color.black.opacity(0.30), radius: 14, x: 0, y: 10)
        }
    }

    private var proToast: some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: "crown.fill")
                    .foregroundColor(.yellow)

                Text("Enjoy Pro features ✨")
                    .foregroundColor(.white)
                    .font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
            .padding(.top, 58)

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
                .scaledToFit()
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

// MARK: - Reusable UI

private struct ModernBackground: View {
    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            RadialGradient(
                colors: [
                    Color.white.opacity(0.10),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 40,
                endRadius: 340
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [
                    Color.white.opacity(0.06),
                    Color.clear
                ],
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

// MARK: - AI Data Consent Sheet

struct AIDataConsentView: View {
    var onAgree: () -> Void
    var onDecline: () -> Void

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.07, blue: 0.12)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Handle
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 40, height: 5)
                    .padding(.top, 16)
                    .padding(.bottom, 28)

                // Icon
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

                // Title
                Text("Data & Privacy")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.bottom, 18)

                // Body text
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
                        icon: "hand.raised.fill",
                        text: NSLocalizedString("Your data is used only to provide the AI features and is **not used for advertising**.", comment: "")
                    )
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)

                // Agree button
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

                // Decline button
                Button(action: onDecline) {
                    Text("Not Now")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white.opacity(0.5))
                        .frame(height: 48)
                }
                .padding(.bottom, 8)
            }
        }
        .presentationDetents([.fraction(0.72)])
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
