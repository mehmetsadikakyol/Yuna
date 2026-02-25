import SwiftUI


struct PremiumEnumSelectorRow<T>: View
where T: Hashable & CaseIterable & RawRepresentable,
      T.RawValue == String {

    let title: String
    @Binding var selection: T

    @State private var showSheet = false

    var body: some View {

        HStack(spacing: 12) {

            Text(title)
                .foregroundColor(.white.opacity(0.85))
                .font(.system(size: 14, weight: .semibold))

            Spacer()

            Button {
                showSheet = true
            } label: {
                HStack(spacing: 6) {
                    Text(selection.rawValue.capitalized)
                        .foregroundColor(.white)
                        .font(.system(size: 13, weight: .semibold))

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
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.50),
                                            Color(red: 0.00, green: 0.79, blue: 0.65).opacity(0.35)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1
                                )
                        )
                )
            }
        }
        .sheet(isPresented: $showSheet) {
            PremiumEnumSheet(
                title: title,
                selection: $selection
            )
            .presentationDetents([.medium])
        }
    }
}

struct PremiumEnumSheet<T>: View
where T: Hashable & CaseIterable & RawRepresentable,
      T.RawValue == String {

    let title: String
    @Binding var selection: T

    var body: some View {

        VStack(spacing: 18) {

            Capsule()
                .fill(Color.white.opacity(0.25))
                .frame(width: 36, height: 5)
                .padding(.top, 6)

            Text(NSLocalizedString("Select", comment: "") + " \(title)")
                .foregroundColor(.white)
                .font(.system(size: 20, weight: .bold))

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(T.allCases), id: \.self) { value in
                        row(value)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackgroundColor)
        .preferredColorScheme(.dark)
    }

    private func row(_ value: T) -> some View {

        let isSelected = selection == value

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selection = value
            }
        } label: {
            HStack {
                Text(value.rawValue.capitalized)
                    .foregroundColor(.white)
                    .font(.system(size: 15, weight: .semibold))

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


struct AvatarConfigureView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let avatarId: Int
    let numberOfAvatars: Int

    @State private var draft: AvatarConfig = .default
    @State private var costumeIndex: Int = 0

    private let repo = AvatarConfigRepo.shared

    var body: some View {
        ZStack {
            AvatarConfigBackground()

            VStack(spacing: 0) {

                header
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {

                        // Costume
                        configCard {
                            VStack(alignment: .leading, spacing: 14) {
                                cardTitle(NSLocalizedString("Costume", comment: ""), icon: "tshirt.fill",
                                         gradient: [Color(red: 0.00, green: 0.79, blue: 0.65),
                                                    Color(red: 0.18, green: 0.42, blue: 0.88)])
                                costumeSelector
                            }
                        }

                        // Name
                        configCard {
                            VStack(alignment: .leading, spacing: 14) {
                                cardTitle(NSLocalizedString("Name", comment: ""), icon: "pencil",
                                         gradient: [Color(red: 0.41, green: 0.19, blue: 0.76),
                                                    Color(red: 0.62, green: 0.27, blue: 0.95)])

                                TextField("Yuna", text: $draft.assistantName)
                                    .textInputAutocapitalization(.words)
                                    .autocorrectionDisabled()
                                    .padding(.horizontal, 14)
                                    .frame(height: 50)
                                    .background(Color.white.opacity(0.07))
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                                    )
                                    .foregroundColor(.white)
                            }
                        }

                        // Personality
                        configCard {
                            VStack(alignment: .leading, spacing: 14) {
                                cardTitle(NSLocalizedString("Personality", comment: ""), icon: "sparkles",
                                         gradient: [Color(red: 0.96, green: 0.83, blue: 0.37),
                                                    Color(red: 0.85, green: 0.55, blue: 0.20)])

                                PremiumEnumSelectorRow(
                                    title: NSLocalizedString("Vibe", comment: ""),
                                    selection: $draft.persona.vibe
                                )

                                DividerLine()

                                PremiumEnumSelectorRow(
                                    title: NSLocalizedString("Expressiveness", comment: ""),
                                    selection: $draft.persona.expressiveness
                                )

                                DividerLine()

                                PremiumEnumSelectorRow(
                                    title: NSLocalizedString("Verbosity", comment: ""),
                                    selection: $draft.persona.verbosity
                                )

                                DividerLine()

                                PremiumEnumSelectorRow(
                                    title: NSLocalizedString("Playfulness", comment: ""),
                                    selection: $draft.persona.playfulness
                                )
                            }
                        }

                        // Apply
                        applyButton
                            .padding(.top, 4)
                            .padding(.bottom, 30)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                }
            }
        }
        .onAppear {
            repo.bootstrap(numberOfAvatars: numberOfAvatars)
            draft = AvatarConfigRepo.shared.getConfig(avatarId: avatarId, numberOfAvatars: 2)
            costumeIndex = draft.costume
        }
        .statusBarHidden(true)
    }

    // MARK: - Reusable card builder

    private func configCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(16)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    private func cardTitle(_ text: String, icon: String, gradient: [Color]) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
            }
            Text(text)
                .foregroundColor(.white)
                .font(.system(size: 16, weight: .bold))
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 44, height: 44)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.09))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    )
            }

            Spacer()

            Text("Avatar Settings")
                .foregroundColor(.white)
                .font(.system(size: 18, weight: .bold))

            Spacer()

            Color.clear.frame(width: 44, height: 44)
        }
    }

    // MARK: - Costume Selector

    private var costumeSelector: some View {
        HStack(spacing: 12) {
            Button { prevCostume() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 40, height: 40)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.09))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    )
            }

            Spacer()

            VStack(spacing: 10) {
                costumeImage(costumeIndex: currentCostume)
                    .frame(width: 60, height: 104)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.45),
                                        Color(red: 0.00, green: 0.79, blue: 0.65).opacity(0.35)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.5
                            )
                    )

                Text(NSLocalizedString("Costume", comment: "") + " \(currentCostume + 1)")
                    .foregroundColor(.white.opacity(0.85))
                    .font(.system(size: 13, weight: .semibold))

                // Capsule dots (logo colors for active)
                HStack(spacing: 6) {
                    ForEach(0..<costumeCount, id: \.self) { i in
                        if i == currentCostume {
                            Capsule()
                                .fill(LinearGradient(
                                    colors: [
                                        Color(red: 0.41, green: 0.19, blue: 0.76),
                                        Color(red: 0.00, green: 0.79, blue: 0.65)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ))
                                .frame(width: 20, height: 6)
                        } else {
                            Circle()
                                .fill(Color.white.opacity(0.22))
                                .frame(width: 6, height: 6)
                        }
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: costumeIndex)
            }

            Spacer()

            Button { nextCostume() } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
                    .frame(width: 40, height: 40)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.09))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    )
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func costumeImage(costumeIndex: Int) -> some View {
        let name = "avatar_\(avatarId)_costume_\(costumeIndex)"
        if UIImage(named: name) != nil {
            Image(name)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "tshirt.fill")
                .foregroundColor(.white.opacity(0.35))
                .font(.system(size: 28, weight: .semibold))
        }
    }

    // MARK: - Apply Button

    private var applyButton: some View {
        Button {
            if (AppRepo.cachedPlan() == .free) {
                AppRepo.showMessage(
                    question: NSLocalizedString("Unlock Customization", comment: ""),
                    text: NSLocalizedString("Upgrade to access advanced avatar customization and create a look that matches your vibe.", comment: ""),
                    showCancel: true
                ) { result in
                    if result { appState.route = .paywall }
                }
            } else {
                draft.assistantName = draft.assistantName.trimmingCharacters(in: .whitespacesAndNewlines)
                if draft.assistantName.isEmpty { draft.assistantName = "Yuna" }
                draft.costume = currentCostume
                AvatarConfigRepo.shared.setConfig(draft, avatarId: avatarId, numberOfAvatars: 2)
                dismiss()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(red: 0.05, green: 0.05, blue: 0.15).opacity(0.7))
                Text("Apply")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Color(red: 0.05, green: 0.05, blue: 0.15))
            }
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

    // MARK: - Helpers (logic unchanged)

    private var currentCostume: Int { costumeIndex }
    private var costumeCount: Int { 2 }

    private func prevCostume() {
        let all = costumeCount
        costumeIndex = (costumeIndex - 1 + all) % all
    }

    private func nextCostume() {
        let all = costumeCount
        costumeIndex = (costumeIndex + 1) % all
    }
}

// MARK: - Divider

private struct DividerLine: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 1)
            .padding(.vertical, 2)
    }
}

// MARK: - Background (logo colors, matches MainView)

private struct AvatarConfigBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.040, green: 0.038, blue: 0.105),
                    Color(red: 0.030, green: 0.035, blue: 0.115)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [Color(red: 0.41, green: 0.19, blue: 0.76).opacity(0.38), Color.clear],
                center: .init(x: 0.15, y: 0.12),
                startRadius: 10,
                endRadius: 220
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [Color(red: 0.00, green: 0.79, blue: 0.65).opacity(0.26), Color.clear],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 240
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [Color(red: 0.96, green: 0.83, blue: 0.37).opacity(0.10), Color.clear],
                center: .init(x: 0.85, y: 0.6),
                startRadius: 0,
                endRadius: 260
            )
            .ignoresSafeArea()
        }
    }
}
