//
//  UnityBridge.swift
//  Yuna
//

import Foundation
import UIKit
import SwiftUI
import Combine
import UnityFramework
import MachO
import Darwin

// UnityFramework tarafının beklediği execute header tipi
#if arch(arm64) || arch(x86_64)
typealias MachHeader = mach_header_64
#else
typealias MachHeader = mach_header
#endif

@MainActor
final class UnityBridge: ObservableObject {

    static let shared = UnityBridge()

    /// Unity Data bundle id (Unity export’ta Data kısmının bundle id’si)
    /// Senin dediğin: com.coreapps.yunaunity
    private let unityDataBundleId = "com.coreapps.yunaunity"

    private var ufw: UnityFramework?
    private var unityRootVC: UIViewController?

    private init() {}

    // MARK: - Public API

    func preloadUnityIfNeeded() {
        if ufw != nil { return }

        guard let framework = loadUnityFramework() else {
            print("❌ UnityBridge: UnityFramework.framework bulunamadı.")
            return
        }

        ufw = framework
        ufw?.setDataBundleId(unityDataBundleId)

        // Unity bazı exportlarda execute header ister
        ufw?.setExecuteHeader(getExecuteHeader())

        print("✅ UnityBridge: UnityFramework hazır. dataBundleId=\(unityDataBundleId)")
    }

    func showUnity() {
        preloadUnityIfNeeded()

        guard let ufw else {
            print("❌ UnityBridge: showUnity çağrıldı ama ufw nil.")
            return
        }

        // Unity runEmbedded yalnız 1 kez (appController nil ise)
        if ufw.appController() == nil {
            print("✅ UnityBridge: Unity runEmbedded başlatılıyor...")
            ufw.runEmbedded(
                withArgc: CommandLine.argc,
                argv: CommandLine.unsafeArgv,
                appLaunchOpts: nil
            )
        }

        guard let root = ufw.appController()?.rootViewController else {
            print("❌ UnityBridge: rootViewController alınamadı.")
            return
        }

        unityRootVC = root

        // Zaten görünürse tekrar present etme
        if isUnityAlreadyVisible(unityRoot: root) {
            print("ℹ️ UnityBridge: Unity zaten görünür (noop).")
            return
        }

        guard let presenter = topMostViewController() else {
            print("❌ UnityBridge: presenter bulunamadı.")
            return
        }

        // Crash fix: Unity VC kendi kendini present edemez
        if presenter === root {
            print("❌ UnityBridge: presenter == unityRoot, present iptal.")
            return
        }

        print("✅ UnityBridge: Unity present ediliyor... presenter=\(type(of: presenter))")
        presenter.present(root, animated: true)
    }

    func hideUnity() {
        guard let unityRootVC else { return }

        if unityRootVC.presentingViewController != nil {
            unityRootVC.dismiss(animated: true)
        } else {
            topMostViewController()?.dismiss(animated: true)
        }
    }

    func unloadUnity() {
        guard let ufw else { return }
        print("ℹ️ UnityBridge: unloadUnity çağrıldı.")
        ufw.unloadApplication()
        self.ufw = nil
        self.unityRootVC = nil
    }

    // MARK: - UnityFramework Loading

    private func loadUnityFramework() -> UnityFramework? {
        let fm = FileManager.default

        // 1) App/Frameworks/UnityFramework.framework
        if let frameworksURL = Bundle.main.privateFrameworksURL {
            let ufwURL = frameworksURL.appendingPathComponent("UnityFramework.framework")
            if fm.fileExists(atPath: ufwURL.path) {
                return loadUnityFramework(from: ufwURL)
            }
        }

        // 2) Bundle fallback
        if let ufwURL = Bundle.main.url(forResource: "UnityFramework", withExtension: "framework") {
            return loadUnityFramework(from: ufwURL)
        }

        return nil
    }

    private func loadUnityFramework(from url: URL) -> UnityFramework? {
        guard let bundle = Bundle(url: url) else {
            print("❌ UnityBridge: Bundle(url:) failed \(url.path)")
            return nil
        }

        if !bundle.isLoaded {
            do {
                try bundle.loadAndReturnError()
            } catch {
                print("❌ UnityBridge: UnityFramework bundle load error: \(error)")
                return nil
            }
        }

        guard let principal = bundle.principalClass as? UnityFramework.Type else {
            print("❌ UnityBridge: principalClass UnityFramework.Type değil.")
            return nil
        }

        guard let framework = principal.getInstance() else {
            print("❌ UnityBridge: UnityFramework.getInstance() nil döndü.")
            return nil
        }

        return framework
    }

    // MARK: - Execute Header (✅ FIXED)

    /// UnityFramework.setExecuteHeader() için doğru tipte pointer döndürür
    typealias MachHeader = mach_header_64

    private func getExecuteHeader() -> UnsafePointer<MachHeader> {
        guard let header = _dyld_get_image_header(0) else {
            fatalError("❌ _dyld_get_image_header(0) returned nil")
        }

        // mach_header*  -> mach_header_64*
        return header.withMemoryRebound(to: MachHeader.self, capacity: 1) { $0 }
    }

    // MARK: - Presenter Helpers

    private func isUnityAlreadyVisible(unityRoot: UIViewController) -> Bool {
        if unityRoot.presentingViewController != nil { return true }
        if let top = topMostViewController() {
            if top === unityRoot { return true }
            if top.presentedViewController === unityRoot { return true }
        }
        return false
    }

    private func topMostViewController() -> UIViewController? {
        guard let root = keyWindowRootViewController() else { return nil }

        var top: UIViewController = root

        while true {
            if let presented = top.presentedViewController {
                top = presented
                continue
            }
            if let nav = top as? UINavigationController, let visible = nav.visibleViewController {
                top = visible
                continue
            }
            if let tab = top as? UITabBarController, let selected = tab.selectedViewController {
                top = selected
                continue
            }
            break
        }

        return top
    }

    private func keyWindowRootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }

        let window = scenes
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })

        return window?.rootViewController
    }
}
