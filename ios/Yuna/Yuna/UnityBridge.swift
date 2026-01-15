import UIKit
import UnityFramework

@_cdecl("YunaUnityReady")
public func YunaUnityReady() {
    // Unity sahne hazır dedi → close butonunu göster
    UnityBridge.shared.setCloseVisible(true)
}

final class UnityBridge: NSObject {

    static let shared = UnityBridge()

    private var ufw: UnityFramework?
    private var hostWindow: UIWindow?
    private var hostRootVC: UIViewController?
    
    public static var unityReady: Bool = false

    // ✅ Close overlay refs (touch bozmasın diye sadece buton alanı kadar)
    private weak var closeButtonContainer: UIView?
    private weak var closeButton: UIButton?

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

        // ✅ X butonu overlay (touch'ı bozmayan minimal container)
        installCloseButton(on: unityVC)
        
        if (UnityBridge.unityReady)
        {
            setCloseVisible(true)
        }

        // ✅ Ekranı Unity'ye çevir
        window.rootViewController = unityVC
        window.makeKeyAndVisible()

        print("✅ UnityBridge: rootViewController -> Unity")
    }

    /// Unity'den çık (native'e dön)
    func hideUnity() {
        guard let window = hostWindow else { return }
        guard let hostRootVC = hostRootVC else { return }

        // (opsiyonel) Unity üstündeki butonu kaldır
        closeButtonContainer?.removeFromSuperview()
        closeButtonContainer = nil
        closeButton = nil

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

        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("YunaUnityReady"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.setCloseVisible(true)
        }
        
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

    // MARK: - Close Button (touch bozmasın)

    // UnityBridge içinde

    private func installCloseButton(on unityVC: UIViewController) {
        if closeButtonContainer != nil { return }

        let container = UIView()
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = true
        container.translatesAutoresizingMaskIntoConstraints = false

        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.tintColor = .white
        button.setImage(UIImage(systemName: "xmark"), for: .normal)
        button.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        button.layer.cornerRadius = 16
        button.clipsToBounds = true
        button.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        container.addSubview(button)
        unityVC.view.addSubview(container)
        unityVC.view.bringSubviewToFront(container)

        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.topAnchor, constant: 12),
            container.trailingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            container.widthAnchor.constraint(equalToConstant: 44),
            container.heightAnchor.constraint(equalToConstant: 44),

            button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            button.topAnchor.constraint(equalTo: container.topAnchor),
            button.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        // ✅ BAŞTA GİZLE
        container.alpha = 0
        container.isHidden = true

        self.closeButtonContainer = container
        self.closeButton = button
    }

    /// Unity sahne hazır olunca çağıracağız
    func setCloseVisible(_ visible: Bool) {
        DispatchQueue.main.async {
            guard let c = self.closeButtonContainer else { return }
            if visible {
                UnityBridge.unityReady = true
                c.isHidden = false
                UIView.animate(withDuration: 0.25) { c.alpha = 1 }
            } else {
                c.alpha = 0
                c.isHidden = true
            }
        }
    }
    
    @objc private func closeTapped() {
        hideUnity()
    }

    // MARK: - Debug Gesture

    @objc private func debugPan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: g.view)
        //print("👆 UNITY SCREEN PAN:", g.state, "pos:", p)
    }
}
