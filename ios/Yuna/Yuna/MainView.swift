import SwiftUI

struct MainView: View {
    @EnvironmentObject var appState: AppState

    @State private var showSettings = false
    @State private var showConfigure = false
    @State private var showProToast = false

    @State private var settings: YunaUserSettings = YunaIdentity.getSettings()
    @State private var avatarIndex: Int = 0
    
    @State private var avatarName: String = ""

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
        }
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView().environmentObject(appState)
        }
        .fullScreenCover(isPresented: $showConfigure, onDismiss: {
            refreshAvatarName()
        }) {
            AvatarConfigureView(
                avatarId: AvatarConfigRepo.shared.getSelectedAvatarId(),
                numberOfAvatars: 2
            )
            .environmentObject(appState)
        }
    }

    // MARK: - UI Pieces

    private var topBar: some View {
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

            Spacer()

            Button {
                Task {
                    let proUser = await AppRepo.isProUser()
                    DispatchQueue.main.async {
                        ProgressHUD.dismiss()
                        if proUser {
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
                    Image(systemName: "crown.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)

                    Text("PRO")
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

                    Picker("", selection: $settings.answerLanguage) {
                        ForEach(YunaLanguage.allCases) { l in
                            Text(l.displayName).tag(l)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )
                }
            }
        }
        .onChange(of: settings.answerLanguage) { _ in
            YunaIdentity.clearConversationId()
            YunaIdentity.setSettings(settings)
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
                            .frame(height: 170) // ⬅️ minör: biraz daha dengeli
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                            )

                        Text(avatarName)
                            .foregroundColor(.white.opacity(0.92))
                            .font(.system(size: 14, weight: .semibold)).onAppear {
                                refreshAvatarName()
                            }

                        avatarControls
                            .padding(.top, 2)
                    }
                    .padding(.vertical, 14)
                    .padding(.horizontal, 14)
                }
                .frame(height: 258) // ⬅️ minör: overall card yüksekliği
            }
        }
    }

    private var avatarControls: some View {
        HStack(spacing: 12) {
            Button {
                prevAvatar()
            } label: {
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

            Button {
                nextAvatar()
            } label: {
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
            .frame(height: 56) // ⬅️ minör: SS’e yakın
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
        }
    }

    private var startButton: some View {
        Button {
            settings.avatar = currentAvatar
            YunaIdentity.setSettings(settings)

            UnityBridge.shared.setActiveAvatarId(avatarIndex)
            UnityBridge.shared.showUnity()
        } label: {
            Text("Start")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.black)
                .frame(width: 270, height: 60) // ⬅️ minör: daha “CTA” gibi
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
