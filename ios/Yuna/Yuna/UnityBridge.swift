import UIKit
import UnityFramework

final class UnityBridge: NSObject {

    static let shared = UnityBridge()

    private var ufw: UnityFramework?
    private var hostWindow: UIWindow?
    private var hostRootVC: UIViewController?

    private var isInitialized: Bool { ufw != nil }

    // MARK: - Public

    /// Unity'yi aç (SwiftUI üstüne PRESENT etme; root VC swap yap)
    func showUnity() {
        if !isInitialized {
            initUnity()
        }

        guard let ufw = ufw else {
            print("❌ UnityBridge: ufw nil")
            return
        }

        guard let window = hostWindow else {
            print("❌ UnityBridge: hostWindow nil")
            return
        }

        guard let unityVC = ufw.appController()?.rootViewController else {
            print("❌ UnityBridge: unityVC nil")
            return
        }

        // ✅ root VC'yi sakla (geri dönebilmek için)
        if hostRootVC == nil {
            hostRootVC = window.rootViewController
        }

        // ✅ Unity view gerçekten touch alabilsin
        unityVC.view.isUserInteractionEnabled = true
        unityVC.view.isMultipleTouchEnabled = true

        // ✅ Debug: Unity ekranda pan geliyor mu?
        let pan = UIPanGestureRecognizer(target: self, action: #selector(debugPan(_:)))
        pan.cancelsTouchesInView = false
        unityVC.view.addGestureRecognizer(pan)

        // ✅ Ekranı Unity'ye çevir
        window.rootViewController = unityVC
        window.makeKeyAndVisible()

        print("✅ UnityBridge: rootViewController -> Unity")
    }

    /// Unity'den çık (native'e dön)
    func hideUnity() {
        guard let window = hostWindow else { return }
        guard let hostRootVC = hostRootVC else { return }

        window.rootViewController = hostRootVC
        window.makeKeyAndVisible()

        print("✅ UnityBridge: rootViewController -> Host")
    }

    // MARK: - Init Unity

    private func initUnity() {
        hostWindow = UIApplication.shared
            .connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })

        guard hostWindow != nil else {
            print("❌ UnityBridge: hostWindow bulunamadı")
            return
        }

        guard let framework = loadUnityFramework() else {
            print("❌ UnityBridge: UnityFramework load edilemedi")
            return
        }

        self.ufw = framework

        // Unity export'ta genelde bu kalır:
        framework.setDataBundleId("com.unity3d.framework")

        framework.runEmbedded(
            withArgc: CommandLine.argc,
            argv: CommandLine.unsafeArgv,
            appLaunchOpts: nil
        )

        print("✅ UnityBridge: runEmbedded OK")
    }

    private func unityFrameworkURL() -> URL? {
        Bundle.main.privateFrameworksURL?.appendingPathComponent("UnityFramework.framework")
    }

    private func loadUnityFramework() -> UnityFramework? {
        if let ufw { return ufw }

        guard let fwURL = unityFrameworkURL() else { return nil }
        guard let bundle = Bundle(url: fwURL) else { return nil }

        if !bundle.isLoaded {
            do { try bundle.load() } catch { return nil }
        }

        guard let principalClass = bundle.principalClass as? UnityFramework.Type else { return nil }
        let framework = principalClass.getInstance()
        return framework
    }

    // MARK: - Debug Gesture

    @objc private func debugPan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: g.view)
        //print("👆 UNITY SCREEN PAN:", g.state, "pos:", p)
    }
}
