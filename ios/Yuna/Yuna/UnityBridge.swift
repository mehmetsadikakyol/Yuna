import UIKit
import UnityFramework

final class UnityBridge: NSObject {

    static let shared = UnityBridge()

    private var ufw: UnityFramework?
    private var hostWindow: UIWindow?

    private var isInitialized: Bool { ufw != nil }

    // MARK: - Public API

    /// Unity'yi aç (start)
    func presentUnity(from presenter: UIViewController) {
        if !isInitialized {
            initUnity()
        }

        guard let ufw else { return }

        // Unity root view controller’ını al
        guard let unityVC = ufw.appController()?.rootViewController else {
            print("❌ UnityBridge: unity rootViewController nil")
            return
        }

        // ✅ 1) Presenter zaten Unity ise (topMost bazen Unity döner) -> present etme
        if presenter === unityVC {
            print("⚠️ UnityBridge: presenter Unity VC, tekrar present etmiyorum.")
            return
        }

        // ✅ 2) Unity zaten ekranda mı? -> tekrar present etme
        if presenter.presentedViewController === unityVC {
            print("⚠️ UnityBridge: Unity zaten presented, tekrar etmiyorum.")
            return
        }

        // ✅ 3) Başka bir VC present edilmişse, onun üstünden present et
        let safePresenter = presenter.topMostPresented()

        unityVC.modalPresentationStyle = .fullScreen
        safePresenter.present(unityVC, animated: true)
    }

    /// Unity’den çık (native'e dön)
    func dismissUnity(animated: Bool = true) {
        guard let ufw else { return }
        ufw.appController()?.rootViewController.dismiss(animated: animated)
    }

    // MARK: - Init Unity

    private func initUnity() {
        hostWindow = UIApplication.shared
            .connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })

        guard hostWindow != nil else {
            print("❌ UnityBridge: hostWindow bulunamadı.")
            return
        }

        guard let framework = loadUnityFramework() else {
            print("❌ UnityBridge: UnityFramework yüklenemedi.")
            return
        }

        self.ufw = framework

        // Unity data bundle id
        // (Sende şu an bu değer çalışıyor, aynen bırakıyorum.)
        framework.setDataBundleId("com.unity3d.framework")

        framework.runEmbedded(
            withArgc: CommandLine.argc,
            argv: CommandLine.unsafeArgv,
            appLaunchOpts: nil
        )
    }

    // MARK: - Framework Loading

    private func unityFrameworkURL() -> URL? {
        Bundle.main.privateFrameworksURL?
            .appendingPathComponent("UnityFramework.framework")
    }

    private func loadUnityFramework() -> UnityFramework? {
        if let ufw { return ufw }

        guard let fwURL = unityFrameworkURL() else {
            print("❌ UnityBridge: privateFrameworksURL yok (frameworks klasörü bulunamadı)")
            return nil
        }

        guard let bundle = Bundle(url: fwURL) else {
            print("❌ UnityBridge: Bundle(url:) failed -> \(fwURL.path)")
            return nil
        }

        if !bundle.isLoaded {
            do {
                try bundle.loadAndReturnError()
            } catch {
                print("❌ UnityBridge: bundle.load() error:", error)
                return nil
            }
        }

        guard let principalClass = bundle.principalClass as? UnityFramework.Type else {
            print("❌ UnityBridge: principalClass UnityFramework.Type değil")
            return nil
        }

        let framework = principalClass.getInstance()
        self.ufw = framework
        return framework
    }
}

// MARK: - Helpers

private extension UIViewController {
    func topMostPresented() -> UIViewController {
        var vc: UIViewController = self
        while let presented = vc.presentedViewController {
            vc = presented
        }
        return vc
    }
}
