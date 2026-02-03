import UIKit
import WebKit

// ✅ Retain-cycle olmasın diye message handler'ı weak proxy ile geçiriyoruz
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class YouTubeWebViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler {

    private let initialURL: URL
    private let titleText: String

    private var webView: WKWebView!
    private var progressView: UIProgressView!

    /// Dismiss sonrası UnityBridge state temizliği için callback
    var onClose: (() -> Void)?
    private var didFireOnClose = false

    /// ✅ Kullanıcı web sayfasında herhangi bir etkileşime girerse 1 kere çağrılır
    var onUserInteraction: (() -> Void)?
    private var didFireUserInteraction = false

    private static let interactionBridgeName = "yunaUserInteract"
    private var weakBridge: WeakScriptMessageHandler?

    // ✅ YouTube SPA/redirect sebebiyle bazen tekrar enjekte edeceğiz
    private let interactionJS = """
    (function () {
      // idempotent
      if (window.__yuna_interact_hooked) return;
      window.__yuna_interact_hooked = true;

      function ping() {
        try { window.webkit.messageHandlers.yunaUserInteract.postMessage("1"); } catch(e) {}
        // one-shot
        remove();
      }

      function add() {
        // capture=true: iframe/overlay katmanlarında daha başarılı
        window.addEventListener('touchstart', ping, true);
        window.addEventListener('pointerdown', ping, true);
        window.addEventListener('mousedown', ping, true);
        //window.addEventListener('click', ping, true);
        window.addEventListener('keydown', ping, true);
        window.addEventListener('wheel', ping, true);
        window.addEventListener('scroll', ping, true);
      }

      function remove() {
        window.removeEventListener('touchstart', ping, true);
        window.removeEventListener('pointerdown', ping, true);
        window.removeEventListener('mousedown', ping, true);
        //window.removeEventListener('click', ping, true);
        window.removeEventListener('keydown', ping, true);
        window.removeEventListener('wheel', ping, true);
        window.removeEventListener('scroll', ping, true);
      }

      add();
    })();
    """

    init(url: URL, titleText: String) {
        self.initialURL = url
        self.titleText = titleText
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .coverVertical
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func fireOnCloseOnce() {
        guard !didFireOnClose else { return }
        didFireOnClose = true
        onClose?()
    }

    private func fireUserInteractionOnce() {
        guard !didFireUserInteraction else { return }
        didFireUserInteraction = true
        onUserInteraction?()
    }

    func performTouchInView(view: UIView) {
        let js = """
        (function () {
            var x = 100;
            var y = 100;
            var el = document.elementFromPoint(x, y);
            if (el) { el.click(); }
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    deinit {
        // KVO cleanup
        if webView != nil {
            webView.removeObserver(self, forKeyPath: "estimatedProgress", context: nil)
            webView.navigationDelegate = nil
            webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.interactionBridgeName)
        }
        weakBridge = nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .black

        // --- WKWebView config ---
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true

        // ✅ JS -> Native interaction hook
        let ucc = WKUserContentController()

        let script = WKUserScript(
            source: interactionJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false // ✅ iframe için kritik
        )
        ucc.addUserScript(script)

        let weak = WeakScriptMessageHandler(self)
        self.weakBridge = weak
        ucc.add(weak, name: Self.interactionBridgeName)

        cfg.userContentController = ucc

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.navigationDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        wv.scrollView.backgroundColor = .black
        wv.backgroundColor = .black
        self.webView = wv

        // --- Top bar + progress ---
        let topBar = makeTopBar()
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let pv = UIProgressView(progressViewStyle: .bar)
        pv.translatesAutoresizingMaskIntoConstraints = false
        pv.progress = 0
        pv.alpha = 0
        self.progressView = pv

        view.addSubview(topBar)
        view.addSubview(progressView)
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 52),

            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),

            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: progressView.bottomAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        // KVO progress
        webView.addObserver(self, forKeyPath: "estimatedProgress", options: [.new], context: nil)

        // Load
        var req = URLRequest(url: initialURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        webView.load(req)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self else { return }
            self.performTouchInView(view: self.webView)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)

        if isBeingDismissed || isMovingFromParent {
            fireOnCloseOnce()
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.interactionBridgeName else { return }
        // ✅ herhangi bir touch/scroll/click/keydown geldi -> timer iptal et
        fireUserInteractionOnce()
    }

    // MARK: - Top Bar

    private func makeTopBar() -> UIView {
        let bar = UIView()
        bar.backgroundColor = UIColor.black.withAlphaComponent(0.85)

        let close = UIButton(type: .system)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.tintColor = .white
        close.setImage(UIImage(systemName: "xmark"), for: .normal)
        close.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        close.layer.cornerRadius = 14
        close.clipsToBounds = true
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        let title = UILabel()
        title.translatesAutoresizingMaskIntoConstraints = false
        title.textColor = .white
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.numberOfLines = 1
        title.textAlignment = .left
        title.text = titleText

        let refresh = UIButton(type: .system)
        refresh.translatesAutoresizingMaskIntoConstraints = false
        refresh.tintColor = .white
        refresh.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        refresh.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        refresh.layer.cornerRadius = 14
        refresh.clipsToBounds = true
        refresh.addTarget(self, action: #selector(refreshTapped), for: .touchUpInside)

        bar.addSubview(close)
        bar.addSubview(title)
        bar.addSubview(refresh)

        NSLayoutConstraint.activate([
            close.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 14),
            close.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 38),
            close.heightAnchor.constraint(equalToConstant: 38),

            refresh.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -14),
            refresh.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            refresh.widthAnchor.constraint(equalToConstant: 38),
            refresh.heightAnchor.constraint(equalToConstant: 38),

            title.leadingAnchor.constraint(equalTo: close.trailingAnchor, constant: 12),
            title.trailingAnchor.constraint(equalTo: refresh.leadingAnchor, constant: -12),
            title.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        ])

        return bar
    }

    // MARK: - Actions

    @objc private func closeTapped() {
        dismiss(animated: true) { [weak self] in
            self?.fireOnCloseOnce()
        }
    }

    @objc private func refreshTapped() {
        webView.reload()
    }

    // MARK: - KVO progress

    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey : Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard keyPath == "estimatedProgress" else { return }
        let p = Float(webView.estimatedProgress)

        progressView.progress = p

        if p < 1.0 {
            if progressView.alpha == 0 {
                UIView.animate(withDuration: 0.15) { self.progressView.alpha = 1 }
            }
        } else {
            UIView.animate(withDuration: 0.2, animations: {
                self.progressView.alpha = 0
            }) { _ in
                self.progressView.progress = 0
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        UIView.animate(withDuration: 0.15) { self.progressView.alpha = 1 }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // ✅ YouTube SPA/redirect: listener'ların kaçmaması için tekrar enjekte
        webView.evaluateJavaScript(interactionJS, completionHandler: nil)

        if webView.estimatedProgress >= 1.0 {
            UIView.animate(withDuration: 0.2, animations: {
                self.progressView.alpha = 0
            }) { _ in
                self.progressView.progress = 0
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        UIView.animate(withDuration: 0.2, animations: {
            self.progressView.alpha = 0
        }) { _ in
            self.progressView.progress = 0
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        UIView.animate(withDuration: 0.2, animations: {
            self.progressView.alpha = 0
        }) { _ in
            self.progressView.progress = 0
        }
    }
}
