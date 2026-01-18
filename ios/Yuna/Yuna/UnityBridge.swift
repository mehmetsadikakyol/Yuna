import UIKit
import UnityFramework

@_cdecl("YunaUnityReady")
public func YunaUnityReady() {
    // Unity sahne hazır dedi → close butonunu göster
    UnityBridge.shared.setCloseVisible(true)
}

@_silgen_name("UnitySendMessage")
func UnitySendMessage(
    _ obj: UnsafePointer<CChar>,
    _ method: UnsafePointer<CChar>,
    _ msg: UnsafePointer<CChar>
)

struct YunaResponse: Codable {
    let text: String
    let action: String
    let emotion: String
    let speed: Float
}


func speakInUnity(from decoded: YunaResponse) {
    // Unity tarafındaki SpeakPayload ile aynı alan adları olmalı
    let payload: [String: Any] = [
        "text": decoded.text,
        "emotion": decoded.emotion,
        "speed": decoded.speed
    ]

    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
          let json = String(data: data, encoding: .utf8)
    else {
        print("❌ speakInUnity: JSON serialize failed")
        return
    }

    json.withCString { msg in
        "YunaUnityBridge".withCString { obj in
            "SpeakFromiOS".withCString { method in
                UnitySendMessage(obj, method, msg)
            }
        }
    }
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

    // ✅ Test button refs
    private weak var testButton: UIButton?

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

        // ✅ X butonu overlay + Test butonu
        installCloseButton(on: unityVC)
        installTestButton(on: unityVC)

        if UnityBridge.unityReady {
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

        // (opsiyonel) Unity üstündeki butonları kaldır
        closeButtonContainer?.removeFromSuperview()
        closeButtonContainer = nil
        closeButton = nil

        testButton?.removeFromSuperview()
        testButton = nil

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

    // MARK: - Test Button (Cloudflare Worker request)

    private func installTestButton(on unityVC: UIViewController) {
        if testButton != nil { return }

        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.setTitle("Test", for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        btn.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        btn.layer.cornerRadius = 12
        btn.clipsToBounds = true
        btn.addTarget(self, action: #selector(testRequestTapped), for: .touchUpInside)

        unityVC.view.addSubview(btn)
        unityVC.view.bringSubviewToFront(btn)

        NSLayoutConstraint.activate([
            btn.topAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.topAnchor, constant: 12),
            btn.trailingAnchor.constraint(equalTo: unityVC.view.safeAreaLayoutGuide.trailingAnchor, constant: -12 - 44 - 10), // X'in soluna
            btn.heightAnchor.constraint(equalToConstant: 32),
            btn.widthAnchor.constraint(equalToConstant: 60),
        ])

        self.testButton = btn
    }

    @objc private func testRequestTapped() {
        Task {
            do {
                /*let response = try await callBackendTest(message: "Hello from iOS 👋", history: [
                    ["role": "user", "content": "Hi Yuna"],
                    ["role": "assistant", "content": "Hi! I'm here 💛"]
                ])*/
                
                let response = try await callBackendTest(message: "Can you please repeat that? Banana and mama and protector and boot and susy.", history: [
                    ["role": "user", "content": "Hi Yuna"],
                    ["role": "assistant", "content": "Hi! I'm here 💛"]
                ])

                print("✅ BACKEND RESPONSE:", response)

                // İstersen Unity'ye de yolla:
                // sendToUnity(jsonString: response.rawJSON)

            } catch {
                print("❌ BACKEND ERROR:", error)
            }
        }
    }

    // MARK: - Networking

    private struct BackendDebugResult {
        let parsed: YunaResponse
        let rawJSON: String
    }

    /// Cloudflare Worker'a POST /chat atar, schema JSON alır
    private func callBackendTest(message: String, history: [[String: String]] = []) async throws -> BackendDebugResult {

        // ✅ BURAYI KENDİ WORKER URL'inle değiştir
        // Örn: https://yuna-worker.<sen>.workers.dev/chat
        let endpoint = "https://yuna-api.example.workers.dev/chat"

        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "UnityBridge", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bad endpoint URL"])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // ✅ Worker auth
        // APP_AUTH_TOKEN'ı iOS'ta bir yerden ver (şimdilik hardcode)
        
        request.setValue("Bearer yuna_app_2026_8dfg9b8kjsk0ocsknf4u3ivhdxa356ydvcd", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "message": message,
            "history": history
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, resp) = try await URLSession.shared.data(for: request)

        guard let http = resp as? HTTPURLResponse else {
            throw NSError(domain: "UnityBridge", code: -2, userInfo: [NSLocalizedDescriptionKey: "No HTTP response"])
        }

        let raw = String(data: data, encoding: .utf8) ?? ""
        if !(200...299).contains(http.statusCode) {
            throw NSError(domain: "UnityBridge", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "HTTP \(http.statusCode) - \(raw)"
            ])
        }

        let decoded = try JSONDecoder().decode(YunaResponse.self, from: data)
        
        // Unity'ye konuşmayı gönder
        speakInUnity(from: decoded)
        
        
        return BackendDebugResult(parsed: decoded, rawJSON: raw)
    }

    // (Opsiyonel) Unity'ye JSON string yollama iskeleti
    // private func sendToUnity(jsonString: String) {
    //     // Unity tarafında bir GameObject + method hazır olmalı:
    //     // UnitySendMessage("Bridge", "OnBackendResponse", jsonString)
    // }

    // MARK: - Debug Gesture

    @objc private func debugPan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: g.view)
        //print("👆 UNITY SCREEN PAN:", g.state, "pos:", p)
    }
}
