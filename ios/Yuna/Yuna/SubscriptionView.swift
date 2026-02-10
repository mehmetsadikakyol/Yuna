import SwiftUI
import AVKit
import Foundation
import Combine

// MARK: - Paywall View (Plus / Pro only)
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

            // 🎥 Video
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
                    .padding(.horizontal, 18)

                // Plans
                ForEach(vm.visiblePlans, id: \.self) { plan in
                    planRow(
                        title: plan.displayTitle,
                        price: vm.priceText(for: plan),
                        selected: vm.selectedPlan == plan,
                        isPopular: plan == .pro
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
                .disabled(vm.isLoading)
                .opacity(vm.isLoading ? 0.7 : 1.0)
            }
        }
        .background(bgColor)
        .overlay(alignment: .top) { topBar }
        .onAppear {
            // Pro ise burayı açmamalı; açıldıysa kapat.
            Task {
                await vm.bootstrapIfNeeded(appState: appState)

                if await AppRepo.isProUser(appState: appState) {
                    DispatchQueue.main.async {
                        appState.route = .main
                    }
                }
            }
        }
    }

    // MARK: - Actions
    private func purchaseSelected() {
        guard !vm.isLoading else { return }

        ProgressHUD.colorBackground = UIColor(red: 0, green: 0, blue: 0, alpha: 0.3)
        ProgressHUD.colorHUD = UIColor(red: 26/255, green: 28/255, blue: 36/255, alpha: 1.0)
        ProgressHUD.colorProgress = .gray
        ProgressHUD.colorAnimation = .gray
        ProgressHUD.colorStatus = .white
        ProgressHUD.animate(NSLocalizedString("Purchase in Progress…", comment: ""), interaction: false)

        Task {
            vm.isLoading = true
            defer { vm.isLoading = false }

            switch vm.selectedPlan {
            case .plus:
                await AppRepo.purchasePlus(appState: appState)
            case .pro:
                await AppRepo.purchasePro(appState: appState)
            case .free:
                break
            }
        }
    }

    // MARK: - Top Bar (Close + Restore + Links)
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

// MARK: - ViewModel (minimal, shared)
final class SubscriptionViewModel: ObservableObject {
    static let shared = SubscriptionViewModel()

    @Published var selectedPlan: AppRepo.Plan = .pro
    @Published var isLoading: Bool = false

    private var didBootstrap = false

    var titleText: String {
        "Get unlimited access"
    }

    var subtitleText: String {
        "Talk without limits, deeper connection, and full customization with Yuna."
    }

    var ctaText: String {
        selectedPlan == .pro ? "Continue (Pro)" : "Continue (Plus)"
    }

    var visiblePlans: [AppRepo.Plan] {
        // free -> plus + pro
        // plus -> pro only
        // pro -> none (paywall should close)
        let p = AppRepo.cachedPlan()
        if p == .pro { return [] }
        if p == .plus { return [.pro] }
        return [.plus, .pro]
    }

    func priceText(for plan: AppRepo.Plan) -> String {
        switch plan {
        case .plus:
            return AppRepo.pricePlus.isEmpty ? "…" : AppRepo.pricePlus
        case .pro:
            return AppRepo.pricePro.isEmpty ? "…" : AppRepo.pricePro
        case .free:
            return ""
        }
    }

    @MainActor
    func bootstrapIfNeeded(appState: AppState) async {
        guard !didBootstrap else { return }
        didBootstrap = true

        // 1) fiyatları çek
        await AppRepo.checkPrices()

        // 2) planı backend’den "claim" ile güncelle (status endpoint yok)
        // - App açılışında hızlı olsun diye receipt refresh yapmıyoruz
        _ = await AppRepo.claimWithServer(appState: appState, allowReceiptRefresh: false)

        // 3) seçimi default ayarla (Free -> Plus+Pro göster, Plus -> sadece Pro göster)
        let p = AppRepo.cachedPlan()
        if p == .free {
            selectedPlan = .plus // free kullanıcıya default Plus göster (istersen .pro yap)
        } else if p == .plus {
            selectedPlan = .pro
        } else {
            selectedPlan = .pro
        }
    }
}
