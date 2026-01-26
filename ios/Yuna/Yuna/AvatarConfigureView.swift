import SwiftUI

struct AvatarConfigureView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var draft: YunaUserSettings = YunaIdentity.getSettings()

    @State private var avatarIndex: Int = 0
    @State private var costumeIndex: Int = 0

    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            VStack(spacing: 14) {

                // Header
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .foregroundColor(.white)
                            .padding(12)
                            .background(Color.black.opacity(0.25))
                            .cornerRadius(14)
                    }

                    Spacer()

                    Text("Avatar Settings")
                        .foregroundColor(.white)
                        .font(.system(size: 18, weight: .bold))

                    Spacer()

                    // spacer to balance
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {

                        // Avatar selector (same logic)
                        card {
                            sectionTitle("Avatar")
                            selectorRow(
                                title: currentAvatar.displayName,
                                onPrev: { prevAvatar() },
                                onNext: { nextAvatar() }
                            )
                        }

                        // Costume selector (same logic)
                        card {
                            sectionTitle("Costume")
                            selectorRow(
                                title: currentCostume.displayName,
                                onPrev: { prevCostume() },
                                onNext: { nextCostume() }
                            )
                            Text("Costume is applied in Unity (not sent to backend).")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.6))
                                .padding(.top, 6)
                        }

                        // Country / Language
                        card {
                            sectionTitle("Search")
                            PickerRow(title: "Country", selection: $draft.resultsCountry) {
                                ForEach(YunaCountry.allCases) { c in
                                    Text(c.displayName).tag(c)
                                }
                            }
                            PickerRow(title: "Language", selection: $draft.answerLanguage) {
                                ForEach(YunaLanguage.allCases) { l in
                                    Text(l.displayName).tag(l)
                                }
                            }
                        }

                        // Name
                        card {
                            sectionTitle("Name")
                            TextField("Yuna", text: $draft.assistantName)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .padding(12)
                                .background(Color.white.opacity(0.10))
                                .cornerRadius(14)
                                .foregroundColor(.white)
                        }

                        // Persona
                        card {
                            sectionTitle("Personality")

                            PickerRow(title: "Vibe", selection: $draft.persona.vibe) {
                                ForEach(YunaVibe.allCases, id: \.self) { v in
                                    Text(v.rawValue.capitalized).tag(v)
                                }
                            }

                            PickerRow(title: "Expressiveness", selection: $draft.persona.expressiveness) {
                                ForEach(YunaExpressiveness.allCases, id: \.self) { v in
                                    Text(v.rawValue.capitalized).tag(v)
                                }
                            }

                            PickerRow(title: "Verbosity", selection: $draft.persona.verbosity) {
                                ForEach(YunaVerbosity.allCases, id: \.self) { v in
                                    Text(v.rawValue.capitalized).tag(v)
                                }
                            }

                            PickerRow(title: "Playfulness", selection: $draft.persona.playfulness) {
                                ForEach(YunaPlayfulness.allCases, id: \.self) { v in
                                    Text(v.rawValue.capitalized).tag(v)
                                }
                            }
                        }

                        // Apply (pro icon)
                        Button {
                            // normalize
                            draft.assistantName = draft.assistantName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if draft.assistantName.isEmpty { draft.assistantName = "Yuna" }

                            // persist avatar/costume from selectors
                            draft.avatar = currentAvatar
                            draft.costume = currentCostume

                            YunaIdentity.setSettings(draft)

                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "crown.fill")
                                    .foregroundColor(.yellow)

                                Text("Apply")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.black)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(
                                LinearGradient(colors: [.yellow, .orange, .pink],
                                               startPoint: .leading,
                                               endPoint: .trailing)
                            )
                            .cornerRadius(18)
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                        }
                        .padding(.bottom, 30)
                    }
                    .padding(.top, 12)
                }
            }
        }
        .onAppear {
            draft = YunaIdentity.getSettings()
            avatarIndex = YunaAvatar.allCases.firstIndex(of: draft.avatar) ?? 0
            costumeIndex = YunaCostume.allCases.firstIndex(of: draft.costume) ?? 0
        }
        .statusBarHidden(true)
    }

    // MARK: - Helpers

    private var currentAvatar: YunaAvatar {
        let all = YunaAvatar.allCases
        return all[max(0, min(avatarIndex, all.count - 1))]
    }

    private var currentCostume: YunaCostume {
        let all = YunaCostume.allCases
        return all[max(0, min(costumeIndex, all.count - 1))]
    }

    private func prevAvatar() {
        let all = YunaAvatar.allCases
        avatarIndex = (avatarIndex - 1 + all.count) % all.count
    }

    private func nextAvatar() {
        let all = YunaAvatar.allCases
        avatarIndex = (avatarIndex + 1) % all.count
    }

    private func prevCostume() {
        let all = YunaCostume.allCases
        costumeIndex = (costumeIndex - 1 + all.count) % all.count
    }

    private func nextCostume() {
        let all = YunaCostume.allCases
        costumeIndex = (costumeIndex + 1) % all.count
    }

    @ViewBuilder
    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .background(Color.white.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .cornerRadius(18)
        .padding(.horizontal, 16)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t)
            .foregroundColor(.white)
            .font(.system(size: 14, weight: .bold))
    }

    private func selectorRow(title: String, onPrev: @escaping () -> Void, onNext: @escaping () -> Void) -> some View {
        HStack {
            Button(action: onPrev) {
                Image(systemName: "chevron.left")
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.black.opacity(0.25))
                    .cornerRadius(12)
            }

            Spacer()

            Text(title)
                .foregroundColor(.white)
                .font(.system(size: 15, weight: .semibold))

            Spacer()

            Button(action: onNext) {
                Image(systemName: "chevron.right")
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.black.opacity(0.25))
                    .cornerRadius(12)
            }
        }
        .padding(.top, 4)
    }
}

// Generic picker row
private struct PickerRow<T: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: T
    let content: () -> Content

    var body: some View {
        HStack {
            Text(title)
                .foregroundColor(.white.opacity(0.85))
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Picker("", selection: $selection) {
                content()
            }
            .pickerStyle(.menu)
            .tint(.white)
        }
        .padding(.top, 6)
    }
}
