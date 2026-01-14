import UIKit
import UnityFramework

final class UnityBridge: NSObject {

    static let shared = UnityBridge()

    private var ufw: UnityFramework!
    private var hostWindow: UIWindow?

    // Unity daha önce başlatıldı mı?
    private var isInitialized: Bool { ufw != nil }

    // MARK: - Public API

    /// Unity'yi aç (start)
    func presentUnity(from presenter: UIViewController) {
        if !isInitialized {
            initUnity()
        }

        guard let ufw else { return }

        // Unity root view controller’ını al
        let unityVC = ufw.appController()?.rootViewController
        unityVC?.modalPresentationStyle = .fullScreen

        if let unityVC {
            presenter.present(unityVC, animated: true)
        }
    }

    /// Unity’den çık (native'e dön)
    func dismissUnity(animated: Bool = true) {
        guard let ufw else { return }
        ufw.appController()?.rootViewController.dismiss(animated: animated)
    }

    // MARK: - Init Unity

    private func initUnity() {
        // host window’u yakala (SwiftUI app’de window’a ihtiyacımız var)
        hostWindow = UIApplication.shared
            .connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })

        guard let hostWindow else {
            print("❌ UnityBridge: hostWindow bulunamadı.")
            return
        }

  
        self.ufw = loadUnityFramework()!

        // Unity data bundle id (Unity export ile uyumlu olmalı)
        ufw.setDataBundleId("com.unity3d.framework")

        // Unity’yi native app içinde başlat
        ufw.runEmbedded(
            withArgc: CommandLine.argc,
            argv: CommandLine.unsafeArgv,
            appLaunchOpts: nil
        )
    }
  
        private func unityFrameworkURL() -> URL? {
            // Embedded frameworks genelde burada olur
            if let url = Bundle.main.privateFrameworksURL?
                .appendingPathComponent("UnityFramework.framework") {
                return url
            }
            return nil
        }

        func loadUnityFramework() -> UnityFramework? {
            if let ufw { return ufw }

            guard let fwURL = unityFrameworkURL() else {
                print("❌ UnityBridge: privateFrameworksURL yok (frameworks klasörü bulunamadı)")
                return nil
            }

            let bundle = Bundle(url: fwURL)
            if bundle == nil {
                print("❌ UnityBridge: Bundle(url:) failed -> \(fwURL.path)")
                return nil
            }

            if bundle?.isLoaded == false {
                do {
                    try bundle?.load()
                } catch {
                    print("❌ UnityBridge: bundle.load() error:", error)
                    return nil
                }
            }

            // UnityFramework principal class
            guard let principalClass = bundle?.principalClass as? UnityFramework.Type else {
                print("❌ UnityBridge: principalClass UnityFramework.Type değil")
                return nil
            }

            let framework = principalClass.getInstance()
            self.ufw = framework
            return framework
        }
    
}
