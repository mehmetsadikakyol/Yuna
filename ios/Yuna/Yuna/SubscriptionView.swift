import SwiftUI


struct PaywallGradient: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color.black.opacity(0.15),
                Color.black.opacity(0.45),
                Color.black.opacity(0.75)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}


struct SubscriptionPaywallView: View {

    @StateObject private var vm = SubscriptionViewModel.shared

    var body: some View {
        ZStack {

            // 🎬 Video Background
            LoopingVideoView(videoName: "paywall")
                .ignoresSafeArea()

            // 🌗 Gradient Overlay
            PaywallGradient()

            // 🧱 Content
            VStack(spacing: 0) {

                header

                Spacer()

                plans

                continueButton
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 30)
        }
        .onAppear {
            //vm.refreshFromStatic()
        }
    }
}


extension SubscriptionPaywallView {

    var header: some View {
        HStack {
            Button {
                //vm.close()
            } label: {
                Image(systemName: "xmark")
                    .foregroundColor(.white)
                    .font(.system(size: 18, weight: .semibold))
            }

            Spacer()

            Button {
                vm.restore()
            } label: {
                Text(NSLocalizedString("Restore", comment: ""))
                    .foregroundColor(.white.opacity(0.85))
                    .font(.system(size: 14, weight: .medium))
            }
        }
        .padding(.top, 12)
    }
}

extension SubscriptionPaywallView {

    var plans: some View {
        VStack(spacing: 14) {

            PlanCard(
                title: "Weekly",
                price: vm.priceWeekly,
                //isSelected: vm.selected == .weekly
                isSelected: true
            ) {
                //vm.select(.weekly)
            }

            PlanCard(
                title: "Yearly",
                price: vm.priceYearly,
                //isSelected: vm.selected == .yearly,
                isSelected: false,
                
                badge: "SAVE 70%"
            ) {
                //vm.select(.yearly)
            }
        }
    }
}

struct PlanCard: View {

    let title: String
    let price: String
    let isSelected: Bool
    var badge: String? = nil
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            ZStack(alignment: .topLeading) {

                RoundedRectangle(cornerRadius: 16)
                    .fill(isSelected ? Color("#1C2A2F") : Color.black.opacity(0.4))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(isSelected ? Color.purple : Color.white.opacity(0.2), lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .foregroundColor(.white)
                        .font(.system(size: 16, weight: .semibold))

                    Text(price)
                        .foregroundColor(.white.opacity(0.85))
                        .font(.system(size: 14))
                }
                .padding(16)

                if let badge {
                    Text(badge)
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.purple)
                        .cornerRadius(6)
                        .offset(x: 16, y: -10)
                }
            }
        }
    }
}


extension SubscriptionPaywallView {

    var continueButton: some View {
        Button {
            vm.purchaseSelected()
        } label: {
            Text(NSLocalizedString("Continue", comment: ""))
                .foregroundColor(.white)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(
                    LinearGradient(
                        colors: [.purple, .pink],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .cornerRadius(16)
        }
        .padding(.top, 20)
    }
}

/*
struct SubscriptionView: View {

    @StateObject private var vm = SubscriptionViewModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.appBackgroundColor.ignoresSafeArea()

            VStack(spacing: 20) {

                Spacer()

                Text("Go Pro")
                    .font(.largeTitle.bold())
                    .foregroundColor(.white)

                VStack(spacing: 12) {

                    planCard(
                        title: "Weekly",
                        price: vm.freeTrialEnabled ? vm.priceTrialWeekly : vm.priceWeeklyDirect,
                        selected: vm.selectedPurchaseType == .weekly || vm.selectedPurchaseType == .weeklyDirect
                    ) {
                        vm.selectWeekly()
                    }

                    planCard(
                        title: "Yearly",
                        price: vm.freeTrialEnabled ? vm.priceTrialYearly : vm.priceYearlyDirect,
                        selected: vm.selectedPurchaseType == .yearly || vm.selectedPurchaseType == .yearlyDirect
                    ) {
                        vm.selectYearly()
                    }
                }

                freeTrialToggle

                Button {
                    vm.purchaseSelected()
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.MidSellColor)
                        .foregroundColor(.black)
                        .cornerRadius(14)
                }

                Button("Restore Purchases") {
                    vm.restore()
                }
                .foregroundColor(.gray)
                .padding(.top, 8)

                Spacer(minLength: 30)
            }
            .padding()

            if vm.isLoading {
                Color.black.opacity(0.3).ignoresSafeArea()
                ProgressView()
                    .scaleEffect(1.3)
            }
        }
    }

    // MARK: - Components

    func planCard(title: String, price: String, selected: Bool, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .foregroundColor(.white)

            Text(price)
                .foregroundColor(.gray)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(selected ? Color(red: 28/255, green: 42/255, blue: 47/255) : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(selected ? Color.MidSellColor : Color.avmixLine, lineWidth: 1)
        )
        .cornerRadius(12)
        .onTapGesture(perform: action)
    }

    var freeTrialToggle: some View {
        HStack {
            Image(systemName: vm.freeTrialEnabled ? "checkmark.circle.fill" : "circle")
                .foregroundColor(vm.freeTrialEnabled ? .MidSellColor : .gray)

            VStack(alignment: .leading) {
                Text("Free Trial")
                    .foregroundColor(.white)
                Text("Cancel anytime")
                    .font(.caption)
                    .foregroundColor(.gray)
            }

            Spacer()
        }
        .padding()
        .background(Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.avmixLine, lineWidth: 1)
        )
        .onTapGesture {
            vm.toggleFreeTrial()
        }
    }
}
*/
