import SwiftUI
import AVKit

// MARK: - Purchase Types

// MARK: - Paywall View
struct SubscriptionPaywallView: View {

    @EnvironmentObject var appState: AppState
    @ObservedObject var vm = SubscriptionViewModel.shared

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
            
            // 🎥 Video (safe area dahil)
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
            ).frame(height: videoSize.height)
            
         

            VStack(spacing: 20) {

                Spacer()

                // Title
                Text("Get unlimited access")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 30)

                // Description
                Text("Talk without limits, deeper connection, and full customization with Yuna.")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                    .padding(.horizontal, 18)

                // Free Trial Toggle
                
                if (AppRepo.freeTrialAvailable)
                {
                    freeTrialToggle
                }

                // Weekly
                planRow(
                    title: "Weekly",
                    price: vm.freeTrialEnabled
                        ? "Then " + AppRepo.priceWeekly + "/week"
                        : AppRepo.priceWeeklyDirect + "/week",
                    selected: vm.selectedPurchaseType == .weekly || vm.selectedPurchaseType == .weeklyDirect, isPopular: true, isTrialEnabled: vm.freeTrialEnabled
                )
                .onTapGesture {
                    vm.selectWeekly()
                }

                // Yearly
                planRow(
                    title: "Yearly",
                    price: vm.freeTrialEnabled
                        ? "Then " + AppRepo.priceYearly + "/year"
                        : AppRepo.priceYearlyDirect + "/year",
                    selected: vm.selectedPurchaseType == .yearly || vm.selectedPurchaseType == .yearlyDirect, isPopular: false, isTrialEnabled: vm.freeTrialEnabled
                )
                .onTapGesture {
                    vm.selectYearly()
                }

                // Continue Button
                Button {
                    print("PURCHASE:", vm.selectedPurchaseType)
                    
                    ProgressHUD.colorBackground = UIColor.init(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.3)
                    ProgressHUD.colorHUD = UIColor.init(red: 26.0/255.0, green: 28.0/255.0, blue: 36.0/255.0, alpha: 1.0)
                    ProgressHUD.colorProgress = .gray
                    ProgressHUD.colorAnimation = .gray
                    ProgressHUD.colorStatus = .white
                    ProgressHUD.animate(NSLocalizedString("Purchase in Progress…", comment: ""), interaction: false)
                    
                    
                    if (vm.selectedPurchaseType == .weekly)
                    {
                        AppRepo.purchase(AppRepo.purchaseWeekly, appState: appState)
                    }
                    else if (vm.selectedPurchaseType == .yearly)
                    {
                        AppRepo.purchase(AppRepo.purchaseYearly, appState: appState)
                    }
                    else if (vm.selectedPurchaseType == .weeklyDirect)
                    {
                        AppRepo.purchase(AppRepo.purchaseWeeklyDirect, appState: appState)
                    }
                    else if (vm.selectedPurchaseType == .yearlyDirect)
                    {
                        AppRepo.purchase(AppRepo.purchaseYearlyDirect, appState: appState)
                    }
                    
                    
                } label: {
                    Text("Continue")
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
            }
        }
        .background(bgColor)
        .overlay(alignment: .top) {
            topBar
        }
    }

    // MARK: - Top Bar (Close + Restore + Links)
    private var topBar: some View {
        HStack(alignment: .top) {

            // ❌ Close (sol üst)
            Button {
                // main view'e dön
                appState.route = .main   // <- sende route farklıysa değiştir
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .padding(6)
                    .contentShape(Rectangle())
            }

            Spacer()

            // Sağ üst linkler
            VStack(alignment: .trailing, spacing: 10) {

                Button {
                    ProgressHUD.colorBackground = UIColor.init(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.3)
                    ProgressHUD.colorHUD = UIColor.init(red: 26.0/255.0, green: 28.0/255.0, blue: 36.0/255.0, alpha: 1.0)
                    ProgressHUD.colorProgress = .gray
                    ProgressHUD.colorAnimation = .gray
                    ProgressHUD.colorStatus = .white
                    ProgressHUD.animate(NSLocalizedString("Restore in Progress…", comment: ""), interaction: false)
                    
                    AppRepo.restorePurchases(appState: appState)
                } label: {
                    Text("Restore")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(.white)
                        .underline()
                }
                
                if (AppRepo.checkFixed() == false)
                {
                    
                    Button {
                        // Privacy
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
                        // Terms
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
        .padding(.top, 2) // safe area ile birlikte çalışır
        .padding(.leading, 26)
        
    }

    // Safe area top padding (status bar / notch)
    private var safeAreaTopPadding: CGFloat {
        // iOS 26 UIScreen.main kullanmadan:
        // SwiftUI içinde safe area ölçmek için küçük bir hack: default 0 bırakıp üst padding'i biraz artırmak yeterli.
        // İstersen bunu GeometryReader ile çok net hale de getiririz.
        24
    }

    // MARK: - Free Trial Toggle
    private var freeTrialToggle: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {

                if vm.freeTrialEnabled {
                    Text("Free access enabled!")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white)

                    Text(AppRepo.priceTrialWeekly + " due today")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.yellow)
                } else {
                    Text("Not sure yet?")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white)

                    Text("Enable Free Access")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.6))
                }
            }

            Spacer()

            Image(systemName: vm.freeTrialEnabled ? "checkmark.circle.fill" : "circle")
                .foregroundColor(vm.freeTrialEnabled ? Color.MidSellColor : .gray)
                .font(.system(size: 22))
        }
        .padding()
        .contentShape(Rectangle()) // ✅ boşluklar dahil tüm satır tıklanır
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(vm.freeTrialEnabled ? selectedBG : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(vm.freeTrialEnabled ? Color.MidSellColor : Color.gray.opacity(0.5), lineWidth: 1)
        )
        .padding(.horizontal, 30)
        .onTapGesture {
            vm.toggleFreeTrial()
        }
    }
    
    // MARK: - Plan Row
    private func planRow(
        title: String,
        price: String,
        selected: Bool,
        isPopular: Bool,
        isTrialEnabled: Bool
    ) -> some View {

        ZStack(alignment: .topLeading) {

            HStack {
                Text(title)
                    .foregroundColor(.white)
                    .font(.system(size: 16, weight: .medium))

                Spacer()

                // ✅ Sadece fiyat (tek satır) -> yükseklik sabit kalır
                Text(price)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                    .padding(.trailing, 16)
                    .offset(y: isTrialEnabled ? 10 : 0) // trial varsa fiyat biraz aşağı
            }
            .padding()
            .frame(height: 60) // ✅ SABİT YÜKSEKLİK (ClipIt gibi)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(selected ? selectedBG : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Color.MidSellColor : Color.gray.opacity(0.5), lineWidth: 1)
            )
            // ✅ Trial yazısı yer kaplamadan üstte görünür
            .overlay(alignment: .trailing) {
                if isTrialEnabled {
                    Text("Free for 3 days")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.trailing, 32)
                        .padding(.top, -22)
                }
            }

            // ⭐ MOST POPULAR
            if isPopular {
                Text("MOST POPULAR")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.init(red: 128/255.0, green: 64/255.0, blue: 255/255.0)))
                    .offset(x: 20, y: -10)
            }
        }
        .padding(.horizontal, 30)
    }
}
