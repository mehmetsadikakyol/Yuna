//
//  SubscriptionPaywallView.swift
//  Yuna
//
//  ✅ Free: Plus + Pro göster
//  ✅ Plus: sadece Pro göster
//  ✅ Pro: paywall açılmamalı (açılırsa kapat)
//

import SwiftUI
import AVKit
import Combine

struct SubscriptionPaywallView: View {

    @EnvironmentObject var appState: AppState
    @ObservedObject private var vm = SubscriptionViewModel.shared

    private let bgColor = Color.appBackgroundColor
    private let selectedBG = Color(red: 28/255, green: 42/255, blue: 47/255)

    private var videoSize: (width: CGFloat, height: CGFloat) {
        var h = (WindowSize.width * 5) / 4
        h = min(h, WindowSize.height - 350)
        let w = (h / 5) * 4
        return (w, h)
    }

    var body: some View {
        ZStack(alignment: .top) {

            Color.appBackgroundColor
                .ignoresSafeArea()

            LoopingVideoView(videoName: "paywall")
                .ignoresSafeArea(edges: .top)
                .frame(height: videoSize.height)

            LinearGradient(
                gradient: Gradient(stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .clear, location: 0.65),
                    .init(color: Color.appBackgroundColor, location: 1.0)
                ]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: videoSize.height)

            VStack(spacing: 18) {

                Spacer()

                Text(vm.titleText)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 30)

                Text(vm.subtitleText)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                    .padding(.horizontal, 30)

                ForEach(vm.visiblePlans, id: \.self) { plan in
                    planRow(
                        title: plan.displayTitle,
                        price: vm.priceText(for: plan),
                        selected: vm.selectedPlan == plan,
                        isPopular: plan == .ultra
                    )
                    .onTapGesture { vm.selectedPlan = plan }
                }

                Button {
                    purchaseSelected()
                } label: {
                    Text(vm.ctaText)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(
                            LinearGradient(
                                colors: [.SellColor1, .SellColor2, .SellColor3],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .cornerRadius(16)
                }
                .padding(.horizontal, 30)
                .padding(.bottom, 40)
                .disabled(vm.isLoading || vm.visiblePlans.isEmpty)
                .opacity((vm.isLoading || vm.visiblePlans.isEmpty) ? 0.7 : 1.0)
            }
        }
        .background(bgColor)
        .overlay(alignment: .top) { topBar }
        .onAppear {
            Task {
                await vm.bootstrapIfNeeded(appState: appState)

                // Pro ise burayı açmamalı
                if await AppRepo.cachedPlan() == .ultra {
                    await MainActor.run { appState.route = .main }
                }
            }
        }
    }

    private func purchaseSelected() {
        guard !vm.isLoading else { return }

        ProgressHUD.colorBackground = UIColor(red: 0, green: 0, blue: 0, alpha: 0.3)
        ProgressHUD.colorHUD = UIColor(red: 26/255, green: 28/255, blue: 36/255, alpha: 1.0)
        ProgressHUD.colorProgress = .gray
        ProgressHUD.colorAnimation = .gray
        ProgressHUD.colorStatus = .white
        ProgressHUD.animate(NSLocalizedString("Purchase in Progress…", comment: ""), interaction: false)

        Task {
            let prePlan = AppRepo.cachedPlan()

            
            await MainActor.run { vm.isLoading = true }
            defer { Task { @MainActor in vm.isLoading = false
                ProgressHUD.dismiss() } }

            switch vm.selectedPlan {
            case .plus:
                await AppRepo.purchasePlus(appState: appState)
            case .pro:
                await AppRepo.purchasePro(appState: appState)
            case .ultra:
                await AppRepo.purchaseUltra(appState: appState)
            case .free:
                break
            }

            await AppRepo.getCredits()
            
            let currentPlan = AppRepo.cachedPlan()
            // satın alma sonrası plan cache değişmiş olmalı
            await MainActor.run {
                vm.forceRefreshUI()
                ProgressHUD.dismiss()
                
                if (currentPlan != prePlan && ( currentPlan == .plus || currentPlan == .pro || currentPlan == .ultra))
                {
                    AppRepo.showMessage(question: NSLocalizedString("Thank you", comment: ""), text: NSLocalizedString("Your purchase was successful.", comment: ""), showCancel: false, completion:  { (result) in
                      
                        appState.route = .main
                        
                    })
                    
                   
                }
            }
        }
    }

    // MARK: - Top Bar
    private var topBar: some View {
        HStack(alignment: .top) {

            Button {
                appState.route = .main
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .padding(6)
                    .contentShape(Rectangle())
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 10) {

                Button {
                    ProgressHUD.colorBackground = UIColor(red: 0, green: 0, blue: 0, alpha: 0.3)
                    ProgressHUD.colorHUD = UIColor(red: 26/255, green: 28/255, blue: 36/255, alpha: 1.0)
                    ProgressHUD.colorProgress = .gray
                    ProgressHUD.colorAnimation = .gray
                    ProgressHUD.colorStatus = .white
                    ProgressHUD.animate(NSLocalizedString("Restore in Progress…", comment: ""), interaction: false)

                    Task {
                        await AppRepo.restorePurchases(appState: appState)

                        await MainActor.run {
                            vm.forceRefreshUI()
                            ProgressHUD.dismiss()
                            
                            appState.route = .main
                        }
                    }
                } label: {
                    Text("Restore")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(.white)
                        .underline()
                }

                if (AppRepo.checkFixed() == false) {
                    Button {
                        if let url = URL(string: "http://yuna.coreapps.co/privacy-policy.html") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Text("Privacy Policy")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundColor(.white)
                            .underline()
                    }

                    Button {
                        if let url = URL(string: "http://yuna.coreapps.co/terms-of-use.html") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Text("Terms of Use")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundColor(.white)
                            .underline()
                    }
                }
            }
            .padding(.trailing, 30)
        }
        .padding(.top, 2)
        .padding(.leading, 26)
    }

    // MARK: - Plan Row
    private func planRow(
        title: String,
        price: String,
        selected: Bool,
        isPopular: Bool
    ) -> some View {

        ZStack(alignment: .topLeading) {
            HStack {
                Text(title)
                    .foregroundColor(.white)
                    .font(.system(size: 16, weight: .medium))

                Spacer()

                Text(price)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                    .padding(.trailing, 16)
            }
            .padding()
            .frame(height: 60)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(selected ? selectedBG : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Color.MidSellColor : Color.gray.opacity(0.5), lineWidth: 1)
            )

            if isPopular {
                Text("BEST VALUE")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(red: 128/255, green: 64/255, blue: 255/255)))
                    .offset(x: 20, y: -10)
            }
        }
        .padding(.horizontal, 30)
    }
}

// MARK: - ViewModel (shared)
final class SubscriptionViewModel: ObservableObject {
    static let shared = SubscriptionViewModel()

    @Published var selectedPlan: AppRepo.Plan = .plus
    @Published var isLoading: Bool = false

    private var didBootstrap = false
    private var uiRefreshTick: Int = 0 // görünür plan listesi cachedPlan'a bağlı; refresh için

    
    var titleText: String {  NSLocalizedString("Unlock more with Yuna", comment: "")
    }
    
    var subtitleText: String {
        switch selectedPlan {
        case .plus:
            return NSLocalizedString("Get daily 5,000 voice credits & 100 chat messages with full avatar customization.", comment: "")
        case .pro:
            return NSLocalizedString("Get daily 11,000 voice credits & 250 chat messages with full avatar customization.", comment: "")
        case .ultra:
            return NSLocalizedString("Get daily 30,000 voice credits & 1000 chat messages with full avatar customization.", comment: "")
        case .free:
            return ""
        }
    }

    var ctaText: String {
        NSLocalizedString("Continue", comment: "")
    }

    var visiblePlans: [AppRepo.Plan] {
        _ = uiRefreshTick // depends
        let p = AppRepo.cachedPlan()
        if p == .ultra { return [] }
        if p == .pro { return [.ultra] }
        if p == .plus { return [.pro, .ultra] }
        return [.plus, .pro]
    }

    func priceText(for plan: AppRepo.Plan) -> String {
        switch plan {
        case .plus:
            return AppRepo.pricePlus.isEmpty ? "…" : AppRepo.pricePlus
        case .pro:
            return AppRepo.pricePro.isEmpty ? "…" : AppRepo.pricePro
        case .ultra:
            return AppRepo.priceUltra.isEmpty ? "…" : AppRepo.priceUltra
        case .free:
            return ""
        }
    }

    func forceRefreshUI() {
        uiRefreshTick += 1
        // seçimi de kurala göre düzelt
        let p = AppRepo.cachedPlan()
        if p == .free { selectedPlan = .plus }
        else if p == .plus { selectedPlan = .pro }
        else if p == .pro { selectedPlan = .ultra }
        else { selectedPlan = .ultra }
    }


    @MainActor
    func bootstrapIfNeeded(appState: AppState) async {
        guard !didBootstrap else { return }
        didBootstrap = true

        // 3) seçim
        let p = AppRepo.cachedPlan()
        if p == .free { selectedPlan = .plus }
        else if p == .plus { selectedPlan = .pro }
        else if p == .pro { selectedPlan = .ultra }
        else { selectedPlan = .ultra }
    }
}
