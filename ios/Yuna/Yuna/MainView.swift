import SwiftUI

struct MainView: View {
    @EnvironmentObject var appState: AppState

    @State private var showSettings = false
    @State private var showConfigure = false
    @State private var showProToast = false

    @State private var settings: YunaUserSettings = YunaIdentity.getSettings()
    @State private var avatarIndex: Int = 0

    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            VStack(spacing: 14) {

                // Top bar
                HStack {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(12)
                            .contentShape(Rectangle())
                    }

                    Spacer()

                    Button {
                        Task {
                            let proUser = await AppRepo.isProUser()
                            DispatchQueue.main.async {
                                ProgressHUD.dismiss()

                                if proUser {
                                    showProToast = true
                                } else {
                                    appState.route = .paywall
                                }
                            }
                        }

                    } label: {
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
                .padding(.top, 8)
                .padding(.horizontal, 8)

                Spacer(minLength: 6)

                // ✅ Language (per user) - ABOVE avatar selector
                VStack(spacing: 10) {
                    Text("Language")
                        .foregroundColor(.white)
                        .font(.system(size: 18, weight: .bold))

                    ZStack {
                        RoundedRectangle(cornerRadius: 22)
                            .fill(Color.white.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22)
                                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                            )

                        HStack {
                            Text("Language")
                                .foregroundColor(.white.opacity(0.85))
                                .font(.system(size: 14, weight: .semibold))

                            Spacer()

                            Picker("", selection: $settings.answerLanguage) {
                                ForEach(YunaLanguage.allCases) { l in
                                    Text(l.displayName).tag(l)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(.white)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                    .padding(.horizontal, 18)

                    Text("Used for speech recognition and voice features.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.6))
                        .padding(.horizontal, 22)
                }
                .onChange(of: settings.answerLanguage) { _ in
                    YunaIdentity.clearConversationId()
                    YunaIdentity.setSettings(settings)
                    
                }

                Spacer(minLength: 6)

                // Avatar selector
                VStack(spacing: 10) {
                    Text("Choose your avatar")
                        .foregroundColor(.white)
                        .font(.system(size: 18, weight: .bold))

                    ZStack {
                        RoundedRectangle(cornerRadius: 22)
                            .fill(Color.white.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22)
                                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                            )
                            .frame(height: 240)

                        VStack(spacing: 10) {
                            avatarImage(for: currentAvatar)
                                .frame(height: 180)

                            Text(currentAvatar.displayName)
                                .foregroundColor(.white.opacity(0.9))
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .padding(.horizontal, 18)
                    }
                    .padding(.horizontal, 18)

                    HStack(spacing: 14) {
                        Button {
                            prevAvatar()
                        } label: {
                            Image(systemName: "chevron.left")
                                .foregroundColor(.white)
                                .font(.system(size: 16, weight: .bold))
                                .frame(width: 48, height: 48)
                                .background(Color.black.opacity(0.25))
                                .cornerRadius(16)
                        }

                        Button {
                            nextAvatar()
                        } label: {
                            Image(systemName: "chevron.right")
                                .foregroundColor(.white)
                                .font(.system(size: 16, weight: .bold))
                                .frame(width: 48, height: 48)
                                .background(Color.black.opacity(0.25))
                                .cornerRadius(16)
                        }
                    }
                }

                // Configure avatar
                Button {
                    showConfigure = true
                } label: {
                    Text("Configure Avatar")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Color.white.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                        .cornerRadius(18)
                        .padding(.horizontal, 18)
                }
                .padding(.top, 6)

                Spacer(minLength: 10)

                // Start
                Button {
                    // selections already in `settings` (including language)
                    settings.avatar = currentAvatar
                    YunaIdentity.setSettings(settings)

                    UnityBridge.shared.setActiveAvatarId(avatarIndex)
                    UnityBridge.shared.showUnity()
                } label: {
                    Text("Start")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.black)
                        .frame(width: 220, height: 56)
                        .background(
                            LinearGradient(
                                colors: [.SellColor1, .SellColor2, .SellColor3],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .cornerRadius(16)
                }

                Spacer(minLength: 10)
            }

            if showProToast {
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: "crown.fill").foregroundColor(.yellow)
                        Text("Enjoy Pro features ✨")
                            .foregroundColor(.white)
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.55))
                    .cornerRadius(14)

                    Spacer()
                }
                .padding(.top, 60)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        showProToast = false
                    }
                }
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
        .fullScreenCover(isPresented: $showConfigure) {
            AvatarConfigureView(avatarId: AvatarConfigRepo.shared.getSelectedAvatarId(), numberOfAvatars: 2)
                .environmentObject(appState)
        }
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
    }

    private func nextAvatar() {
        let all = YunaAvatar.allCases
        avatarIndex = (avatarIndex + 1) % all.count
        UnityBridge.shared.setActiveAvatarId(avatarIndex)
        settings.avatar = currentAvatar
        YunaIdentity.setSettings(settings)
    }

    @ViewBuilder
    private func avatarImage(for avatar: YunaAvatar) -> some View {
        if UIImage(named: avatar.imageAssetName) != nil {
            Image(avatar.imageAssetName)
                .resizable()
                .scaledToFit()
        } else {
            ZStack {
                Circle().fill(Color.white.opacity(0.12))
                Text(String(avatar.displayName.prefix(1)))
                    .foregroundColor(.white)
                    .font(.system(size: 44, weight: .bold))
            }
            .frame(width: 140, height: 140)
        }
    }
}
