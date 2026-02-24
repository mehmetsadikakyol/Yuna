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
                        .font(.system(size: 14, weight: .semibold))

                    Image(systemName: "chevron.down")
                        .foregroundColor(.white.opacity(0.6))
                        .font(.system(size: 11, weight: .bold))
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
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
                    .fill(isSelected
                          ? Color.white.opacity(0.14)
                          : Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(isSelected ? 0.25 : 0.08), lineWidth: 1)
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
            ModernBackground()

            VStack(spacing: 14) {

                header
                    .padding(.horizontal, 18)
                    .padding(.top, 12)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {

                        // Costume (image-based)
                        ModernCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("Costume")
                                        .foregroundColor(.white)
                                        .font(.system(size: 16, weight: .bold))
                                    Spacer()
                                }

                                costumeSelector
                            }
                        }
                        .padding(.horizontal, 16) // ✅ burası kenardan boşluğu garantiliyor

                        // Name
                        ModernCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Name")
                                    .foregroundColor(.white)
                                    .font(.system(size: 16, weight: .bold))

                                TextField("Yuna", text: $draft.assistantName)
                                    .textInputAutocapitalization(.words)
                                    .autocorrectionDisabled()
                                    .padding(.horizontal, 14)
                                    .frame(height: 54)
                                    .background(Color.white.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                                    )
                                    .foregroundColor(.white)
                            }
                        }
                        .padding(.horizontal, 16) // ✅

                        // Personality
                        ModernCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Personality")
                                    .foregroundColor(.white)
                                    .font(.system(size: 16, weight: .bold))
                                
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
                        .padding(.horizontal, 16) // ✅

                        // Apply
                        applyButton
                            .padding(.horizontal, 16) // ✅
                            .padding(.top, 4)
                            .padding(.bottom, 30)
                    }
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

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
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

            Text("Avatar Settings")
                .foregroundColor(.white)
                .font(.system(size: 18, weight: .bold))

            Spacer()

            Color.clear.frame(width: 46, height: 46)
        }
    }

    // MARK: - Costume UI

    private var costumeSelector: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )

            HStack(spacing: 12) {
                Button { prevCostume() } label: {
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

                Spacer()

                costumeImage(costumeIndex: currentCostume)
                    .frame(width: 54, height: 93)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )

                VStack(alignment: .center, spacing: 4) {
                    Text(NSLocalizedString("Costume", comment: "") + " \(currentCostume + 1)")
                        .foregroundColor(.white.opacity(0.92))
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 90, alignment: .center) // ⬅️ KRİTİK

                    HStack(spacing: 6) {
                        ForEach(0..<costumeCount, id: \.self) { i in
                            Circle()
                                .fill(Color.white.opacity(i == currentCostume ? 0.95 : 0.25))
                                .frame(width: i == currentCostume ? 7 : 6,
                                       height: i == currentCostume ? 7 : 6)
                        }
                    }
                }

                Spacer()

                Button { nextCostume() } label: {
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
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
        }
        .frame(height: 132)
    }

    @ViewBuilder
    private func costumeImage(costumeIndex: Int) -> some View {
        // Asset convention: avatar_<avatarId>_costume_<costumeIndex>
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

    // MARK: - Apply

    private var applyButton: some View {
        Button {
            
            if (AppRepo.cachedPlan() == .free)
            {
                AppRepo.showMessage(question: NSLocalizedString("Unlock Customization", comment: ""), text: NSLocalizedString("Upgrade to access advanced avatar customization and create a look that matches your vibe.", comment: ""), showCancel: true, completion:  { (result) in
                  
                    if result
                    {
                        appState.route = .paywall
                    }
                })
                
               
            }
            else
            {
                draft.assistantName = draft.assistantName.trimmingCharacters(in: .whitespacesAndNewlines)
                if draft.assistantName.isEmpty { draft.assistantName = "Yuna" }

                draft.costume = currentCostume

                AvatarConfigRepo.shared.setConfig(draft, avatarId: avatarId, numberOfAvatars: 2)
                dismiss()
            }
                
                

        } label: {
            HStack(spacing: 10) {
                Image(systemName: "crown.fill")
                    .foregroundColor(.yellow)

                Text("Apply")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.black)
            }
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

// MARK: - Generic picker row

private struct PickerRow<T: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: T
    let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .foregroundColor(.white.opacity(0.85))
                .font(.system(size: 14, weight: .semibold))

            Spacer()

            Picker("", selection: $selection) { content() }
                .pickerStyle(.menu)
                .tint(.white)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
        }
        .padding(.vertical, 2)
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
