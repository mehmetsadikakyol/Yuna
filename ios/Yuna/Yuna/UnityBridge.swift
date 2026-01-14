import UnityFramework
//
//  UnityBridge.swift
//  Yuna
//

import Foundation
import UIKit
import MachO
import Darwin

final class UnityBridge: NSObject {

    static let shared = UnityBridge()

    private var ufw: UnityFramework?
    private var isUnityRunning = false

    // MARK: - Public

    /// Start butonunda sadece bunu çağır
    func startUnity() {
        if isUnityRunning {
            showUnity()
            return
        }

        guard let loaded = loadUnityFramework() else {
            print("❌ UnityBridge: UnityFramework yüklenemedi. startUnity abort.")
            return
        }

        self.ufw = loaded

        loaded.setExecuteHeader(executeHeaderPtr())
        loaded.setDataBundleId("com.unity3d.framework")

        loaded.runEmbedded(
            withArgc: CommandLine.argc,
            argv: CommandLine.unsafeArgv,
            appLaunchOpts: nil
        )

        isUnityRunning = true
        print("✅ UnityBridge: Unity runEmbedded ok. showUnity çağrılıyor...")
        showUnity()
    }

    /// Unity view’i göster
    func showUnity() {
        // 🔥 Eğer ufw nil ise burada da yüklemeyi dene
        if ufw == nil {
            print("⚠️ UnityBridge: ufw nil. showUnity içinde tekrar yüklemeyi deniyorum...")
            ufw = loadUnityFramework()
        }

        guard let ufw else {
            print("❌ UnityBridge: showUnity çağrıldı ama ufw nil. (Unity hiç yüklenemedi)")
            return
        }

        guard let unityVC = ufw.appController()?.rootViewController else {
            print("❌ UnityBridge: Unity rootViewController bulunamadı (appController nil olabilir).")
            return
        }

        unityVC.modalPresentationStyle = .fullScreen

        if let top = topViewController() {
            // Zaten gösteriliyorsa tekrar present etme
            if top.presentedViewController === unityVC { return }
            top.present(unityVC, animated: true)
            print("✅ UnityBridge: Unity VC presented.")
        } else {
            print("❌ UnityBridge: topViewController bulunamadı.")
        }
    }

    func unloadUnity() {
        guard let ufw else { return }
        ufw.unloadApplication()
        isUnityRunning = false
        self.ufw = nil
        print("✅ UnityBridge: Unity unload.")
    }

    // MARK: - Framework loading

    private func loadUnityFramework() -> UnityFramework? {

        // 0) Eğer UnityFramework class zaten RAM’deyse onu dene
        if let existing = ufw { return existing }

        // 1) App içindeki Frameworks dizini (en sık doğru olan)
        let builtIn = Bundle.main.builtInPlugInsPath ?? ""
        let privateFw = Bundle.main.privateFrameworksPath ?? ""
        let fwDir = Bundle.main.bundlePath + "/Frameworks"

        let candidates = [
            privateFw + "/UnityFramework.framework",
            fwDir + "/UnityFramework.framework",
            builtIn + "/UnityFramework.framework"
        ]

        for path in candidates {
            if FileManager.default.fileExists(atPath: path) {
                print("✅ UnityBridge: UnityFramework bulundu -> \(path)")
                if let ufw = loadUnityFramework(at: path) {
                    return ufw
                } else {
                    print("❌ UnityBridge: bulundu ama load edilemedi -> \(path)")
                }
            } else {
                // Debug için istersen aç:
                // print("ℹ️ UnityBridge: yok -> \(path)")
            }
        }

        // 2) Bundle search fallback
        if let bundlePath = Bundle.main.path(forResource: "UnityFramework", ofType: "framework") {
            print("✅ UnityBridge: fallback path bulundu -> \(bundlePath)")
            return loadUnityFramework(at: bundlePath)
        }

        print("❌ UnityBridge: UnityFramework.framework hiçbir path’te bulunamadı.")
        print("ℹ️ Debug: privateFrameworksPath=\(Bundle.main.privateFrameworksPath ?? "nil")")
        print("ℹ️ Debug: bundlePath=\(Bundle.main.bundlePath)")
        return nil
    }

    private func loadUnityFramework(at path: String) -> UnityFramework? {
        guard let bundle = Bundle(path: path) else {
            print("❌ UnityBridge: Bundle(path:) nil -> \(path)")
            return nil
        }

        if !bundle.isLoaded {
            do { try bundle.loadAndReturnError() }
            catch {
                print("❌ UnityBridge: bundle.load error -> \(error)")
                return nil
            }
        }

        guard let principal = bundle.principalClass as? UnityFramework.Type else {
            print("❌ UnityBridge: principalClass UnityFramework.Type değil -> \(path)")
            return nil
        }

        return principal.getInstance()
    }

    // MARK: - Execute header (arm64 fix)

    private func executeHeaderPtr() -> UnsafePointer<MachHeader> {
        guard let hdr = _dyld_get_image_header(0) else {
            fatalError("UnityBridge: _dyld_get_image_header(0) nil")
        }
        return UnsafeRawPointer(hdr).assumingMemoryBound(to: MachHeader.self)
    }

    // MARK: - Top VC

    private func topViewController(base: UIViewController? = nil) -> UIViewController? {
        let baseVC: UIViewController?

        if let base { baseVC = base }
        else {
            if let ws = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
               let key = ws.windows.first(where: { $0.isKeyWindow }) {
                baseVC = key.rootViewController
            } else {
                baseVC = UIApplication.shared.windows.first(where: { $0.isKeyWindow })?.rootViewController
            }
        }

        guard let root = baseVC else { return nil }

        if let nav = root as? UINavigationController {
            return topViewController(base: nav.visibleViewController)
        }
        if let tab = root as? UITabBarController, let selected = tab.selectedViewController {
            return topViewController(base: selected)
        }
        if let presented = root.presentedViewController {
            return topViewController(base: presented)
        }
        return root
    }
}
