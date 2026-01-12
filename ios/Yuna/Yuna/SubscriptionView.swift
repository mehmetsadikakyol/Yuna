import SwiftUI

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
